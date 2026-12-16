using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Runtime.CompilerServices;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Windows;
using Perch.Core.Protocol;
using Perch.Core.State;

namespace Perch.App;

/// Minimal INotifyPropertyChanged base for the display rows.
public abstract class Observable : INotifyPropertyChanged
{
    public event PropertyChangedEventHandler? PropertyChanged;
    protected void OnPropertyChanged([CallerMemberName] string? name = null) =>
        PropertyChanged?.Invoke(this, new PropertyChangedEventArgs(name));
    protected bool Set<T>(ref T field, T value, [CallerMemberName] string? name = null)
    {
        if (EqualityComparer<T>.Default.Equals(field, value)) return false;
        field = value;
        OnPropertyChanged(name);
        return true;
    }
}

/// One session row in the sidebar. Status text mirrors the macOS client's derivation.
public sealed class SessionRow : Observable
{
    public string Id { get; }
    private string _title = string.Empty;
    private string _status = string.Empty;
    private string _subtitle = string.Empty;
    private bool _isBusy;
    private bool _isPending;
    private bool _isSelected;

    public SessionRow(SessionSummary summary)
    {
        Id = summary.Id;
        Update(summary);
    }

    public void Update(SessionSummary summary)
    {
        Set(ref _title, string.IsNullOrWhiteSpace(summary.Title) ? "未命名会话" : summary.Title);
        Set(ref _subtitle, summary.Cwd);
        Set(ref _isBusy, summary.Busy);
        Set(ref _isPending, summary.Pending > 0);
        Set(ref _status, DeriveStatus(summary));
    }

    public string Title { get => _title; set => Set(ref _title, value); }
    public string Status { get => _status; set => Set(ref _status, value); }
    public string Subtitle { get => _subtitle; set => Set(ref _subtitle, value); }
    public bool IsBusy { get => _isBusy; set => Set(ref _isBusy, value); }
    public bool IsPending { get => _isPending; set => Set(ref _isPending, value); }
    public bool IsSelected { get => _isSelected; set => Set(ref _isSelected, value); }

    internal static string DeriveStatus(SessionSummary summary) =>
        summary.Pending > 0 ? "等你处理"
        : summary.Busy ? "运行中"
        : summary.Error is not null ? "出错"
        : summary.Cancelled == true ? "已停止"
        : "就绪";
}

/// One message waiting in the bridge's own next-turn queue. The row only shows what the
/// bridge holds; dropping it is the reader's own decision and nothing acts on its own.
public sealed class QueuedRow : Observable
{
    private string _text = string.Empty;
    private bool _isParked;

    public QueuedRow(QueuedMessage message, BridgeSnapshot snapshot)
    {
        Id = message.Id;
        Update(message, snapshot);
    }

    public string Id { get; }
    public BridgeSnapshot Snapshot { get; private set; } = null!;
    public bool CanCancel { get; private set; }
    public bool CanDismiss { get; private set; }

    public string Text { get => _text; private set => Set(ref _text, value); }
    public bool IsParked { get => _isParked; private set => Set(ref _isParked, value); }

    public string StateText { get; private set; } = string.Empty;

    public void Update(QueuedMessage message, BridgeSnapshot snapshot)
    {
        Snapshot = snapshot;
        Text = string.IsNullOrWhiteSpace(message.Text) ? "（仅附件）" : message.Text;
        IsParked = message.IsParked || snapshot.QueuePaused == true;
        CanCancel = message.IsKnownUnsent(snapshot.Provider);
        CanDismiss = message.DeliveryUncertain == true && snapshot.QueuePaused == true &&
            snapshot.QueueOrEmpty[0].Id == Id;
        StateText = message.DeliveryUncertain == true ? $"可能已送达，请先核对原会话。请求 ID {Id}"
            : !CanCancel ? "请先升级桥接服务，旧版无法确认消息是否已送达。"
            : IsParked ? "已暂停，恢复队列后按序发送" : "排队中，当前回合结束后按序发送";
        OnPropertyChanged(nameof(StateText));
        OnPropertyChanged(nameof(CanCancel));
        OnPropertyChanged(nameof(CanDismiss));
    }
}

/// One projected message block rendered as a chat row.
public sealed class MessageRow
{
    public MessageRow(MessageBlock block)
    {
        Kind = block.Kind;
        Text = block.Text;
        ToolName = block.ToolName;
        IsError = block.IsError;
    }

    public BlockKind Kind { get; }
    public string Text { get; }
    public string? ToolName { get; }
    public bool IsError { get; }

    public bool IsUser => Kind == BlockKind.UserPrompt;
    public bool IsAssistant => Kind == BlockKind.AssistantText;
    public bool IsSystemNote => Kind == BlockKind.SystemNote;
    public bool IsThinking => Kind == BlockKind.Thinking;
    public bool IsTool => Kind is BlockKind.ToolCall or BlockKind.ToolResult;

    public string Header => Kind switch
    {
        BlockKind.UserPrompt => "你",
        BlockKind.AssistantText => "Agent",
        BlockKind.Thinking => "思考",
        BlockKind.ToolCall => ToolName is null ? "调用工具" : "调用工具：" + ToolName,
        BlockKind.ToolResult => IsError
            ? (ToolName is null ? "工具报错" : "工具报错：" + ToolName)
            : (ToolName is null ? "工具结果" : "工具结果：" + ToolName),
        BlockKind.SystemNote => "系统",
        _ => string.Empty,
    };

    public Visibility HeaderVisibility => string.IsNullOrEmpty(Header) ? Visibility.Collapsed : Visibility.Visible;

    public Visibility TextVisibility => string.IsNullOrEmpty(Text) ? Visibility.Collapsed : Visibility.Visible;
}

/// One offered option. A question's option records the answer it selects; a select
/// request's option submits the choice.
public sealed class InteractionOption
{
    public InteractionOption(InteractionRow owner, string label, QuestionRow? question = null)
    {
        Owner = owner;
        Label = label;
        Question = question;
    }

    public InteractionRow Owner { get; }
    public QuestionRow? Question { get; }
    public string Label { get; }
}

/// One question of an `AskUserQuestion` request, with what the reader answered.
public sealed class QuestionRow : Observable
{
    private string _answer = string.Empty;

    public QuestionRow(InteractionRow owner, InteractionQuestion question)
    {
        Owner = owner;
        Key = question.Key;
        Header = question.Header;
        Text = question.Text;
        Options = question.Options.Select(label => new InteractionOption(owner, label, this)).ToList();
    }

    public InteractionRow Owner { get; }
    public string Key { get; }
    public string Header { get; private set; }
    public string Text { get; private set; }
    public IReadOnlyList<InteractionOption> Options { get; private set; }

    /// What the reader answered. A poll never resets it, so a typed answer survives
    /// until the request itself leaves the snapshot.
    public string Answer
    {
        get => _answer;
        set { if (Set(ref _answer, value)) Owner.RaiseGates(); }
    }

    public Visibility HeaderVisibility => string.IsNullOrEmpty(Header) ? Visibility.Collapsed : Visibility.Visible;

    /// Refreshes what the bridge now shows, keeping the answer already typed.
    public void Update(InteractionQuestion question)
    {
        Header = question.Header;
        Text = question.Text;
        Options = question.Options.Select(label => new InteractionOption(Owner, label, this)).ToList();
        OnPropertyChanged(nameof(Header));
        OnPropertyChanged(nameof(Text));
        OnPropertyChanged(nameof(Options));
        OnPropertyChanged(nameof(HeaderVisibility));
    }
}

/// A pending approval or question, with the decisions its own shape allows. The row
/// owns what the reader typed and clicked; it never decides anything itself.
public sealed class InteractionRow : Observable
{
    private static readonly string[] GateNames =
    {
        nameof(CanSubmit), nameof(CanApprovePlan), nameof(CanRequestPlanChanges), nameof(CanDeferPlan),
        nameof(CanResumePlan), nameof(CanChoose), nameof(ShowApproval), nameof(ShowSelect), nameof(ShowQuestion),
        nameof(ShowFreeText), nameof(ShowPlanReview), nameof(ShowPlanActions), nameof(ShowPlanResume),
        nameof(HasSubagent),
    };

    private string _title = string.Empty;
    private string _detail = string.Empty;
    private string _subagent = string.Empty;
    private InteractionKind _kind;
    private IReadOnlyList<InteractionOption> _options = Array.Empty<InteractionOption>();
    private string _planContent = string.Empty;
    private bool _planComplete;
    private bool _planDeferred;
    private string _text = string.Empty;
    private string _feedback = string.Empty;
    private bool _isSubmitting;

    public InteractionRow(BridgeInteraction interaction)
    {
        Id = interaction.Id;
        Update(interaction);
    }

    public string Id { get; }
    public string Title { get => _title; private set => Set(ref _title, value); }
    public string Detail { get => _detail; private set => Set(ref _detail, value); }
    public string Subagent { get => _subagent; private set => Set(ref _subagent, value); }
    public InteractionKind Kind { get => _kind; private set => Set(ref _kind, value); }
    public IReadOnlyList<InteractionOption> Options
    {
        get => _options;
        private set { _options = value; OnPropertyChanged(); }
    }
    public ObservableCollection<QuestionRow> Questions { get; } = new();
    public string PlanContent { get => _planContent; private set => Set(ref _planContent, value); }
    public bool PlanComplete { get => _planComplete; private set => Set(ref _planComplete, value); }
    public bool PlanDeferred { get => _planDeferred; private set => Set(ref _planDeferred, value); }

    public string Text { get => _text; set { if (Set(ref _text, value)) RaiseGates(); } }
    public string Feedback { get => _feedback; set { if (Set(ref _feedback, value)) RaiseGates(); } }
    public bool IsSubmitting { get => _isSubmitting; set { if (Set(ref _isSubmitting, value)) RaiseGates(); } }

    public bool ShowApproval => Kind is InteractionKind.Approval or InteractionKind.Confirm;
    public bool ShowSelect => Kind == InteractionKind.Select;
    public bool ShowQuestion => Kind == InteractionKind.Question;
    public bool ShowFreeText => Kind == InteractionKind.FreeText;
    public bool ShowPlanReview => Kind == InteractionKind.PlanReview;
    public bool ShowPlanActions => ShowPlanReview && !PlanDeferred;
    public bool ShowPlanResume => ShowPlanReview && PlanDeferred;
    public bool HasSubagent => !string.IsNullOrEmpty(Subagent);

    /// A decision can be submitted only when the request's own shape allows it: every
    /// question answered, free text filled in, and nothing already in flight.
    public bool CanSubmit => !_isSubmitting && (Kind switch
    {
        InteractionKind.Question => Questions.Count > 0 && Questions.All(q => !string.IsNullOrWhiteSpace(q.Answer)),
        InteractionKind.FreeText => !string.IsNullOrWhiteSpace(_text),
        InteractionKind.PlanReview => false,
        _ => true,
    });
    /// Choosing an option or typing is always allowed while nothing is in flight — a
    /// question with several entries must stay answerable before all of them are filled.
    public bool CanChoose => !_isSubmitting;
    public bool CanApprovePlan => !_isSubmitting && ShowPlanActions && PlanComplete;
    public bool CanRequestPlanChanges => !_isSubmitting && ShowPlanActions && !string.IsNullOrWhiteSpace(_feedback);
    public bool CanDeferPlan => !_isSubmitting && ShowPlanActions;
    public bool CanResumePlan => !_isSubmitting && ShowPlanResume;

    /// Refreshes the row from the snapshot, keeping what the reader already typed.
    public void Update(BridgeInteraction interaction)
    {
        Kind = InteractionAnswer.KindOf(interaction);
        Title = interaction.Title ?? interaction.Name ?? "等待确认";
        // A question and a plan render their own payload below; repeating the raw input
        // JSON here would only be noise.
        Detail = Kind is InteractionKind.Question or InteractionKind.PlanReview
            ? string.Empty
            : RenderDetail(interaction);
        Subagent = SubagentTitle(interaction);
        Options = InteractionAnswer.Options(interaction).Select(label => new InteractionOption(this, label)).ToList();
        UpdateQuestions(interaction);
        UpdatePlan(interaction);
        RaiseGates();
    }

    public InteractionReply Approve() => new(Id, InteractionDecision.Approve);
    public InteractionReply Reject() => new(Id, InteractionDecision.Reject);
    public InteractionReply Cancel() => new(Id, InteractionDecision.Cancel);
    public InteractionReply Choose(string option) => new(Id, InteractionDecision.Choose, Value: option);
    public InteractionReply SubmitText() => new(Id, InteractionDecision.Choose, Value: Text);
    public InteractionReply Answer() => new(Id, InteractionDecision.Answer,
        Answers: Questions.ToDictionary(q => q.Key, q => q.Answer, StringComparer.Ordinal));
    public InteractionReply ApprovePlan() => new(Id, InteractionDecision.ApprovePlan);
    public InteractionReply RequestPlanChanges() => new(Id, InteractionDecision.RequestPlanChanges, Feedback: Feedback);
    public InteractionReply DeferPlan() => new(Id, InteractionDecision.DeferPlan);
    public InteractionReply ResumePlan() => new(Id, InteractionDecision.ResumePlan);

    internal void RaiseGates()
    {
        foreach (var name in GateNames) OnPropertyChanged(name);
    }

    private void UpdateQuestions(BridgeInteraction interaction)
    {
        var questions = InteractionAnswer.Questions(interaction);
        var existing = new Dictionary<string, QuestionRow>(StringComparer.Ordinal);
        foreach (var row in Questions) existing.TryAdd(row.Key, row);
        var next = new List<QuestionRow>(questions.Count);
        foreach (var question in questions)
        {
            if (existing.TryGetValue(question.Key, out var row))
            {
                row.Update(question);
                next.Add(row);
            }
            else
            {
                next.Add(new QuestionRow(this, question));
            }
        }

        var unchanged = next.Count == Questions.Count;
        for (var i = 0; unchanged && i < next.Count; i++) unchanged = ReferenceEquals(next[i], Questions[i]);
        if (unchanged) return;
        Questions.Clear();
        foreach (var row in next) Questions.Add(row);
    }

    private void UpdatePlan(BridgeInteraction interaction)
    {
        if (interaction.PlanReview is not JsonObject plan)
        {
            PlanContent = string.Empty;
            PlanComplete = false;
            PlanDeferred = false;
            return;
        }
        PlanContent = TextOf(plan["content"]) ?? string.Empty;
        PlanComplete = plan["complete"] is { } flag && flag.GetValueKind() == JsonValueKind.True;
        PlanDeferred = string.Equals(TextOf(plan["status"]), "deferred", StringComparison.Ordinal);
    }

    private static string RenderDetail(BridgeInteraction interaction)
    {
        if (interaction.Input is JsonObject input)
        {
            foreach (var key in new[] { "command", "reason", "message", "cwd", "path" })
            {
                if (TextOf(input[key]) is { } value) return key + ": " + value;
            }
            return input.ToJsonString();
        }
        return interaction.Message ?? interaction.Input?.ToJsonString() ?? string.Empty;
    }

    private static string SubagentTitle(BridgeInteraction interaction)
    {
        if (interaction.Subagent is not JsonObject agent) return string.Empty;
        foreach (var key in new[] { "title", "type", "id" })
            if (TextOf(agent[key]) is { Length: > 0 } value) return value;
        return string.Empty;
    }

    private static string? TextOf(JsonNode? node) =>
        node is { } value && value.GetValueKind() == JsonValueKind.String ? value.GetValue<string>() : null;
}
