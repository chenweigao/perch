using Perch.Core.Protocol;

namespace Perch.Core.State;

/// Holds one session's transcript and merges delta snapshots into it.
///
/// The bridge streams by *replacing* message positions, not by appending text: a
/// streaming reply arrives as a full message body at its index on every tick, and a
/// delta names only the indices that changed. Merging by index is what prevents the
/// classic bugs this MVP must avoid — re-appending the growing reply each poll, and
/// letting a late response for an old session overwrite the newly selected one.
///
/// An older page (`before=`) extends the same window backwards: it carries the
/// positions that end exactly where the held window starts, so joining it is a prepend
/// and never a re-append.
///
/// Port of NativeHistoryWindow.merge / NativeAgentSnapshot.applying / .prepending in
/// Sources/WorkbenchCore/NativeAgentProtocol.swift, against the real bridge fixtures.
public sealed class Transcript
{
    /// Messages from absolute index `Start`, so position `Start + i` is `Messages[i]`.
    public IReadOnlyList<BridgeMessage> Messages { get; private set; } = Array.Empty<BridgeMessage>();
    public string? Epoch { get; private set; }
    public int Start { get; private set; }
    public int Total { get; private set; }
    public long Revision { get; private set; }
    /// The revision covered by every page, which can lag the live tail.
    internal long DeltaRevision { get; private set; }
    public string? SessionId { get; private set; }
    public bool HasOlder => Start > 0;

    /// True while an older page has widened the window since the read this transcript
    /// was built from. A delta issued before that widening names positions of the
    /// narrower window, so it is dropped rather than merged — and dropping it must not
    /// cost the older page: the next read asks for the widened window at DeltaRevision.
    public bool WindowExpanded { get; private set; }

    /// A full (paged) snapshot replaces the transcript wholesale.
    public static Transcript FromFull(BridgeSnapshot snapshot)
    {
        var transcript = new Transcript
        {
            SessionId = snapshot.Id,
            Messages = snapshot.MessagesOrEmpty,
            Revision = snapshot.Revision,
            DeltaRevision = snapshot.Revision,
        };
        if (snapshot.History is { } window)
        {
            transcript.Epoch = window.Epoch;
            transcript.Start = window.Start;
            transcript.Total = window.Total;
        }
        else
        {
            // Legacy/unpaged snapshot: no window, the messages are the whole history.
            transcript.Start = 0;
            transcript.Total = snapshot.MessagesOrEmpty.Count;
        }
        return transcript;
    }

    /// Applies a delta response onto the current transcript. Returns false (and leaves
    /// the transcript untouched) when the delta does not belong to this history: a
    /// different session, a replaced epoch, or a base revision that does not match the
    /// held window. The caller then re-reads the full page.
    public bool TryApplyDelta(BridgeSnapshot snapshot, out bool needsFullRead) =>
        TryApplyDelta(snapshot, out needsFullRead, out _);

    /// As above, and reports `windowMoved` when the delta was issued against a window
    /// narrower than the one now held because an older page widened it in the meantime.
    /// Such a delta covers only the suffix we already hold: the caller keeps the older
    /// page and lets the next read ask for the widened window, instead of re-reading the
    /// first page and losing it.
    public bool TryApplyDelta(BridgeSnapshot snapshot, out bool needsFullRead, out bool windowMoved)
    {
        needsFullRead = false;
        windowMoved = false;
        if (snapshot.Id != SessionId) return false;
        var window = snapshot.History;
        var indices = window?.Indices;
        if (window is null || indices is null)
        {
            // Not a delta; treat as a full replacement so the caller can refresh.
            ReplaceFromFull(snapshot);
            return true;
        }
        if (window.Epoch != Epoch)
        {
            // History was replaced on the bridge (a restart or a compaction). The
            // positions we hold are meaningless; force a full re-read.
            needsFullRead = true;
            return false;
        }
        if (window.Start != Start)
        {
            // Widening can change both start and base. Drop an in-flight
            // narrow delta before checking its now-obsolete base.
            if (WindowExpanded && window.Start > Start)
            {
                windowMoved = true;
                return false;
            }
            needsFullRead = true;
            return false;
        }
        if (window.BaseRevision != DeltaRevision || snapshot.Revision < Revision)
        {
            needsFullRead = true;
            return false;
        }

        var messages = snapshot.MessagesOrEmpty;
        if (indices.Count != messages.Count)
        {
            needsFullRead = true;
            return false;
        }

        var merged = Merge(Messages, Start, window.Total, indices, messages);
        if (merged is null)
        {
            needsFullRead = true;
            return false;
        }

        Messages = merged;
        Total = window.Total;
        Revision = DeltaRevision = snapshot.Revision;
        WindowExpanded = false;
        return true;
    }

    /// Adds an older page of the same epoch that ends exactly where the held window
    /// starts. The page only extends history backwards, so the revision and total stay
    /// as held and the next delta reconciles whatever raced it.
    ///
    /// Returns false — leaving the transcript untouched — for anything that does not
    /// join this window exactly: another session, a delta, a replaced epoch, a page that
    /// ends anywhere but at `Start`, or a page whose message count is not the distance
    /// between the two starts. The caller then re-reads the first page rather than
    /// appending positions that may belong to another history.
    public bool TryPrependOlder(BridgeSnapshot page)
    {
        var window = page.History;
        if (page.Id != SessionId || window is null || Epoch is null) return false;
        if (window.Indices is not null) return false;   // a delta, not a page
        if (!string.Equals(window.Epoch, Epoch, StringComparison.Ordinal)) return false;
        if (window.End != Start || window.Start >= Start) return false;
        var messages = page.MessagesOrEmpty;
        if (messages.Count != Start - window.Start) return false;

        var combined = new List<BridgeMessage>(messages.Count + Messages.Count);
        combined.AddRange(messages);
        combined.AddRange(Messages);
        Messages = combined;
        Start = window.Start;
        // A narrow poll may already have advanced past edits on this page.
        DeltaRevision = Math.Min(DeltaRevision, page.Revision);
        WindowExpanded = true;
        return true;
    }

    private void ReplaceFromFull(BridgeSnapshot snapshot)
    {
        var replaced = FromFull(snapshot);
        Messages = replaced.Messages;
        Epoch = replaced.Epoch;
        Start = replaced.Start;
        Total = replaced.Total;
        Revision = DeltaRevision = replaced.Revision;
        SessionId = replaced.SessionId;
        WindowExpanded = false;
    }

    /// Merges changed positions into the window held from absolute index `start`.
    /// `previous` is the messages already held for that window; `changes` must be in
    /// ascending index order, and each index either replaces an existing slot or
    /// appends exactly at the end. The result must fill [start, total) completely.
    /// Returns null on any inconsistency so the caller re-reads rather than showing a
    /// truncated or duplicated transcript.
    internal static IReadOnlyList<BridgeMessage>? Merge(IReadOnlyList<BridgeMessage> previous, int start, int total,
        IReadOnlyList<int> indices, IReadOnlyList<BridgeMessage> changes)
    {
        if (total < start) return null;
        var target = total - start;
        // Retain what we already hold for this window, cut to the new total.
        var combined = new List<BridgeMessage>(Math.Min(previous.Count, target));
        for (var i = 0; i < previous.Count && i < target; i++) combined.Add(previous[i]);

        var last = start - 1;
        for (var i = 0; i < indices.Count; i++)
        {
            var index = indices[i];
            if (index <= last) return null;       // not strictly ascending
            if (index < start) return null;       // before the held window
            if (index >= total) return null;      // past the transcript end
            var offset = index - start;
            if (offset > combined.Count) return null; // a gap we cannot fill
            if (offset == combined.Count) combined.Add(changes[i]);
            else combined[offset] = changes[i];
            last = index;
        }
        // A delta must fully describe [start, total); a short result means positions
        // are missing and the caller must re-read.
        if (combined.Count != target) return null;
        return combined;
    }
}
