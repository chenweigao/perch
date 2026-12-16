using Perch.Core.Protocol;
using Perch.Core.State;

namespace Perch.Core.Tests;

/// Transcript merge correctness against the real bridge fixtures. The bridge streams by
/// replacing message positions and naming changed indices in a delta; merging by index
/// is what stops repeated polls from re-appending the growing reply, and the epoch /
/// baseRevision / start guards are what stop a stale response from corrupting the view.
public class TranscriptMergeTests
{
    private static BridgeSnapshot Read(string name) => Fixtures.Read<BridgeSnapshot>(name);

    [Fact]
    public void FirstPagedSnapshotEstablishesTheWindow()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-paged.json"));
        Assert.Equal("ses-busy", transcript.SessionId);
        Assert.Equal(0, transcript.Start);
        Assert.Equal(2, transcript.Total);
        Assert.False(transcript.HasOlder);
        Assert.NotNull(transcript.Epoch);
        // user prompt + streaming assistant reply
        Assert.Equal(2, transcript.Messages.Count);
        Assert.Contains("正在处理 中文 🚀", transcript.Messages[1].Content.Single().Text);
    }

    [Fact]
    public void DeltaReplacesTheStreamingReplyInPlaceInsteadOfAppending()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-paged.json"));
        var before = transcript.Messages.Count;

        var delta = Read("session-snapshot-delta.json");
        Assert.True(transcript.TryApplyDelta(delta, out var needsFull));
        Assert.False(needsFull);

        // Same count: the reply was replaced, not duplicated.
        Assert.Equal(before, transcript.Messages.Count);
        Assert.Equal(2, transcript.Messages.Count);
        // The grown text is at index 1, exactly where the streaming reply lives.
        Assert.Equal("正在处理 中文 🚀 完成 ✅", transcript.Messages[1].Content.Single().Text);
        Assert.Equal(delta.Revision, transcript.Revision);
    }

    [Fact]
    public void RepeatedDeltasAtTheSameRevisionNeverDuplicate()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-paged.json"));
        var delta = Read("session-snapshot-delta.json");
        Assert.True(transcript.TryApplyDelta(delta, out _));
        // Re-applying the identical delta (a poll that raced) is a no-op-safe replace:
        // baseRevision now differs, so it asks for a full read rather than corrupting.
        var second = transcript.TryApplyDelta(delta, out var needsFull);
        Assert.False(second);
        Assert.True(needsFull);
        // Crucially the transcript is unchanged and not doubled.
        Assert.Equal(2, transcript.Messages.Count);
        Assert.Equal("正在处理 中文 🚀 完成 ✅", transcript.Messages[1].Content.Single().Text);
    }

    [Fact]
    public void DeltaAppendExtendsTheTranscriptWithToolUseAndResult()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-paged.json"));
        Assert.True(transcript.TryApplyDelta(Read("session-snapshot-delta.json"), out _));
        Assert.True(transcript.TryApplyDelta(Read("session-snapshot-delta-append.json"), out var needsFull));
        Assert.False(needsFull);

        // Two original messages + tool_use + tool_result, in index order, no duplicates.
        Assert.Equal(4, transcript.Messages.Count);
        Assert.Equal("codex:item-1", transcript.Messages[1].Id);
        Assert.Equal("codex-tool:item-2", transcript.Messages[2].Id);
        Assert.Equal("codex-result:item-2", transcript.Messages[3].Id);
    }

    [Fact]
    public void DeltaForAnotherSessionIsIgnored()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-paged.json"));
        var other = Read("session-snapshot-delta.json") with { Id = "ses-other" };
        Assert.False(transcript.TryApplyDelta(other, out var needsFull));
        Assert.False(needsFull);
        Assert.Equal(2, transcript.Messages.Count); // untouched
    }

    [Fact]
    public void StaleEpochForcesAFullReadRatherThanMerging()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-paged.json"));
        // A delta claiming a different epoch means history was replaced on the bridge.
        var stale = Read("session-snapshot-delta.json");
        stale = stale with { History = stale.History! with { Epoch = "deadbeefdeadbeef" } };
        Assert.False(transcript.TryApplyDelta(stale, out var needsFull));
        Assert.True(needsFull);
        Assert.Equal(2, transcript.Messages.Count); // not corrupted by the stale delta
    }

    [Fact]
    public void BaseRevisionMismatchForcesAFullRead()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-paged.json"));
        var append = Read("session-snapshot-delta-append.json");
        // Its baseRevision (4) is ahead of what we hold (revision 3 from the paged read),
        // i.e. we missed the delta that produced it. Merge must refuse and ask for a
        // full read rather than splice onto the wrong base.
        var behind = append with { History = append.History! with { BaseRevision = 99 } };
        Assert.False(transcript.TryApplyDelta(behind, out var needsFull));
        Assert.True(needsFull);
        Assert.Equal(2, transcript.Messages.Count);
    }

    [Fact]
    public void WindowStartMismatchForcesAFullRead()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-paged.json"));
        var shifted = Read("session-snapshot-delta.json");
        shifted = shifted with { History = shifted.History! with { Start = 5 } };
        Assert.False(transcript.TryApplyDelta(shifted, out var needsFull));
        Assert.True(needsFull);
        Assert.Equal(2, transcript.Messages.Count);
    }

    [Fact]
    public void IndicesCountMustMatchMessagesOrForceFullRead()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-paged.json"));
        var broken = Read("session-snapshot-delta.json");
        // indices names two positions but only one message is carried.
        broken = broken with { History = broken.History! with { Indices = new[] { 0, 1 } } };
        Assert.False(transcript.TryApplyDelta(broken, out var needsFull));
        Assert.True(needsFull);
    }

    [Fact]
    public void MergeRejectsNonAscendingIndices()
    {
        var previous = new List<BridgeMessage> { Msg(0), Msg(1) };
        var changes = new[] { Msg(1), Msg(0) };
        var result = Transcript.Merge(previous, 0, 2, new[] { 1, 0 }, changes);
        Assert.Null(result);
    }

    [Fact]
    public void MergeRejectsAGapItCannotFill()
    {
        var previous = new List<BridgeMessage> { Msg(0) };
        // index 3 named but window total is only 2 → out of range.
        var result = Transcript.Merge(previous, 0, 2, new[] { 3 }, new[] { Msg(3) });
        Assert.Null(result);
    }

    [Fact]
    public void MergeFillsToTotalWhenDeltaDescribesTheTail()
    {
        var previous = new List<BridgeMessage> { Msg(0), Msg(1) };
        // Append at index 2 (the end) with total 3.
        var result = Transcript.Merge(previous, 0, 3, new[] { 2 }, new[] { Msg(2) });
        Assert.NotNull(result);
        Assert.Equal(3, result!.Count);
        Assert.Equal("m2", result[2].Id);
    }

    [Fact]
    public void MergeReturnsNullWhenResultIsShortOfTotal()
    {
        var previous = new List<BridgeMessage> { Msg(0) };
        // total claims 3 but only indices 0..1 can be filled → short.
        var result = Transcript.Merge(previous, 0, 3, new[] { 1 }, new[] { Msg(1) });
        Assert.Null(result);
    }

    [Fact]
    public void AnOlderPageExtendsTheWindowBackwardsWithoutDuplicating()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-long-paged.json"));
        Assert.Equal(110, transcript.Start);
        Assert.Equal(50, transcript.Messages.Count);
        Assert.True(transcript.HasOlder);
        var revision = transcript.Revision;

        Assert.True(transcript.TryPrependOlder(Read("session-snapshot-long-older.json")));

        Assert.Equal(10, transcript.Start);
        // The page only extends history backwards: the newest message is still last, the
        // total and the revision stay as held, and the next delta reconciles the rest.
        Assert.Equal(150, transcript.Messages.Count);
        Assert.Equal("req-long-5", transcript.Messages[0].Id);
        Assert.Equal("codex:long-79", transcript.Messages[^1].Id);
        Assert.Equal(160, transcript.Total);
        Assert.Equal(revision, transcript.Revision);
        Assert.True(transcript.HasOlder);
        // Nothing was appended twice.
        Assert.Equal(transcript.Messages.Count, transcript.Messages.Select(m => m.Id).Distinct().Count());
    }

    [Fact]
    public void ASecondOlderPageReachesTheStartOfHistory()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-long-paged.json"));
        Assert.True(transcript.TryPrependOlder(Read("session-snapshot-long-older.json")));
        Assert.True(transcript.TryPrependOlder(Read("session-snapshot-long-oldest.json")));

        Assert.Equal(0, transcript.Start);
        Assert.False(transcript.HasOlder);
        Assert.Equal(160, transcript.Messages.Count);
        Assert.Equal("req-long-0", transcript.Messages[0].Id);
        Assert.Equal("codex:long-79", transcript.Messages[^1].Id);
    }

    [Fact]
    public void AnOlderPageOfAnotherEpochIsRefused()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-long-paged.json"));
        var page = Read("session-snapshot-long-older.json");
        // History was replaced on the bridge: the page's positions belong to another
        // epoch, so nothing may be joined onto this window.
        var stale = page with { History = page.History! with { Epoch = "deadbeefdeadbeef" } };
        Assert.False(transcript.TryPrependOlder(stale));
        Assert.Equal(110, transcript.Start);
        Assert.Equal(50, transcript.Messages.Count);
    }

    [Fact]
    public void AnOlderPageForAnotherSessionIsRefused()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-long-paged.json"));
        var other = Read("session-snapshot-long-older.json") with { Id = "ses-other" };
        Assert.False(transcript.TryPrependOlder(other));
        Assert.Equal(110, transcript.Start);
        Assert.Equal(50, transcript.Messages.Count);
    }

    [Fact]
    public void AnOlderPageThatDoesNotEndWhereTheWindowStartsIsRefused()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-long-paged.json"));
        var page = Read("session-snapshot-long-older.json");
        // Ending one position later would leave a hole between the page and the window.
        var shifted = page with { History = page.History! with { End = 111 } };
        Assert.False(transcript.TryPrependOlder(shifted));
        Assert.Equal(110, transcript.Start);
        Assert.Equal(50, transcript.Messages.Count);
    }

    [Fact]
    public void AnOlderPageWhoseMessagesDoNotFillTheGapIsRefused()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-long-paged.json"));
        var page = Read("session-snapshot-long-older.json");
        var shortPage = page with { Messages = page.Messages!.Take(page.Messages!.Count - 1).ToList() };
        Assert.False(transcript.TryPrependOlder(shortPage));
        Assert.Equal(110, transcript.Start);
        Assert.Equal(50, transcript.Messages.Count);
    }

    [Fact]
    public void ADeltaIsNotAnOlderPage()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-long-paged.json"));
        var page = Read("session-snapshot-long-older.json");
        var asDelta = page with { History = page.History! with { Indices = new[] { 0 } } };
        Assert.False(transcript.TryPrependOlder(asDelta));
        Assert.Equal(110, transcript.Start);
    }

    [Fact]
    public void ADeltaIssuedBeforeAnOlderPageIsDroppedWithoutLosingThePage()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-long-paged.json"));
        Assert.True(transcript.TryPrependOlder(Read("session-snapshot-long-older.json")));
        var newest = transcript.Messages[^1];

        // The poll that was in flight was pinned to the narrower window (start 110) the
        // client held before the page arrived. Merging it onto the widened window would
        // splice at the wrong offset, and re-reading the first page would throw the page
        // away — so it is dropped and the next read asks for the widened window.
        var late = Read("session-snapshot-long-paged.json") with
        {
            History = new HistoryWindow(transcript.Epoch!, 110, 160, 160, new[] { 159 }, transcript.Revision),
            Messages = new[] { newest },
        };

        Assert.False(transcript.TryApplyDelta(late, out var needsFullRead, out var windowMoved));
        Assert.False(needsFullRead);
        Assert.True(windowMoved);
        Assert.Equal(10, transcript.Start);
        Assert.Equal(150, transcript.Messages.Count);
    }

    [Fact]
    public void ADelayedPageChangesTheDeltaBaseWithoutAllowingAnOlderTail()
    {
        var latest = Read("session-snapshot-long-paged.json") with { Revision = 4 };
        var transcript = Transcript.FromFull(latest);
        Assert.True(transcript.TryPrependOlder(Read("session-snapshot-long-older.json")));
        Assert.Equal(4, transcript.Revision);
        Assert.Equal(1, transcript.DeltaRevision);

        // A second narrow poll was already in flight when the page landed.
        var narrow = latest with
        {
            Revision = 5, History = latest.History! with { BaseRevision = 4, Indices = new[] { 159 } },
            Messages = new[] { Msg(159) }
        };
        Assert.False(transcript.TryApplyDelta(narrow, out var needsFull, out var moved));
        Assert.True(moved);
        Assert.False(needsFull);
        var stale = narrow with { Revision = 3, History = narrow.History! with { Start = 10, BaseRevision = 1 } };
        Assert.False(transcript.TryApplyDelta(stale, out _));
        Assert.Equal(10, transcript.Start);
        Assert.Equal("codex:long-79", transcript.Messages[^1].Id);
    }

    [Fact]
    public void ADeltaForTheWidenedWindowAppliesAndClearsThePendingWidening()
    {
        var transcript = Transcript.FromFull(Read("session-snapshot-long-paged.json"));
        Assert.True(transcript.TryPrependOlder(Read("session-snapshot-long-older.json")));
        var newest = transcript.Messages[^1];

        // The next read is pinned to the widened window, so it merges in place.
        var next = Read("session-snapshot-long-paged.json") with
        {
            History = new HistoryWindow(transcript.Epoch!, 10, 160, 160, new[] { 159 }, transcript.Revision),
            Messages = new[] { newest },
        };

        Assert.True(transcript.TryApplyDelta(next, out var needsFullRead, out var windowMoved));
        Assert.False(needsFullRead);
        Assert.False(windowMoved);
        Assert.False(transcript.WindowExpanded);
        Assert.Equal(150, transcript.Messages.Count);
        Assert.Equal(10, transcript.Start);
    }

    private static BridgeMessage Msg(int index) =>
        new("m" + index, "assistant", new[] { new MessagePart("text", "t" + index, null, null, null, null, null, null, null) }, null, null);
}
