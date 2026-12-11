using System.Text.Json;
using System.Text.Json.Nodes;
using Perch.Core.Protocol;

namespace Perch.Core.State;

/// What kind of decision a pending request takes. The bridge's `/answer` route branches
/// on the request's own shape, so the kind is derived from the interaction itself.
public enum InteractionKind
{
    /// A tool approval (Codex, Claude, Qoder): allow or deny.
    Approval,
    /// OMP `confirm`: allow or deny.
    Confirm,
    /// ACP permission and OMP `select`: pick one offered option, or cancel.
    Select,
    /// `AskUserQuestion`: answer every question.
    Question,
    /// OMP `input` / `editor`: free text, or cancel.
    FreeText,
    /// Claude ExitPlanMode: approve, request changes, defer or resume a plan.
    PlanReview,
}

public enum InteractionDecision
{
    Approve,
    Reject,
    Choose,
    Cancel,
    Answer,
    ApprovePlan,
    RequestPlanChanges,
    DeferPlan,
    ResumePlan,
}

/// One decision about one request, made by the reader. The interaction id travels with
/// it, so a decision can never be applied to a different request.
public sealed record InteractionReply(
    string InteractionId,
    InteractionDecision Decision,
    string? Value = null,
    IReadOnlyDictionary<string, string>? Answers = null,
    string? Feedback = null);

/// One question of an `AskUserQuestion` request. `Key` is the label the bridge expects as
/// the answer's key — the question text as shown, not an internal id.
public sealed record InteractionQuestion(string Key, string Header, string Text, IReadOnlyList<string> Options);

/// Builds the body of `POST /sessions/{id}/answer` from the request the client holds.
///
/// Nothing here decides anything: a decision that does not belong to the request's own
/// shape is refused before a single byte is sent, so a button that does not match the
/// request cannot grant an approval. An approval is only ever `allow` true or false, and
/// only when the reader asked for it.
public static class InteractionAnswer
{
    private const string QuestionName = "AskUserQuestion";

    public static InteractionKind KindOf(BridgeInteraction interaction)
    {
        // Plan review first: a Claude ExitPlanMode request is also a raw `interaction`.
        if (interaction.PlanReview is JsonObject) return InteractionKind.PlanReview;
        if (string.Equals(interaction.Name, QuestionName, StringComparison.Ordinal)) return InteractionKind.Question;
        if (string.Equals(interaction.Type, "interaction", StringComparison.Ordinal)) return InteractionKind.Approval;
        return interaction.Method switch
        {
            "select" => InteractionKind.Select,
            "confirm" => InteractionKind.Confirm,
            _ => InteractionKind.FreeText,
        };
    }

    /// The offered options as labels. ACP sends plain strings and other runtimes send
    /// objects, so the label is read the way the macOS client reads it.
    public static IReadOnlyList<string> Options(BridgeInteraction interaction)
    {
        if (interaction.Options is not JsonArray array) return Array.Empty<string>();
        var labels = new List<string>(array.Count);
        foreach (var node in array)
        {
            var label = LabelOf(node);
            if (!string.IsNullOrEmpty(label)) labels.Add(label);
        }
        return labels;
    }

    /// The questions of an `AskUserQuestion` request, in the order the bridge holds them.
    /// A label the bridge would collapse into one answer is kept once.
    public static IReadOnlyList<InteractionQuestion> Questions(BridgeInteraction interaction)
    {
        if (interaction.Input is not JsonObject input || input["questions"] is not JsonArray array)
            return Array.Empty<InteractionQuestion>();
        var questions = new List<InteractionQuestion>(array.Count);
        var seen = new HashSet<string>(StringComparer.Ordinal);
        foreach (var node in array)
        {
            if (node is not JsonObject question) continue;
            var key = Text(question["question"]) ?? Text(question["id"]);
            if (string.IsNullOrWhiteSpace(key)) continue;
            if (!seen.Add(key)) continue;
            var options = new List<string>();
            if (question["options"] is JsonArray offered)
                foreach (var option in offered)
                {
                    var label = LabelOf(option);
                    if (!string.IsNullOrEmpty(label)) options.Add(label);
                }
            questions.Add(new InteractionQuestion(key, Text(question["header"]) ?? string.Empty, key, options));
        }
        return questions;
    }

    /// The `/answer` body for one decision about one request. Throws PerchException
    /// without sending anything when the decision does not belong to the request.
    public static Dictionary<string, object?> Body(BridgeInteraction interaction, InteractionReply reply)
    {
        if (!string.Equals(reply.InteractionId, interaction.Id, StringComparison.Ordinal))
            throw new PerchException("该答复不属于当前请求，请同步会话后重试。");

        var body = new Dictionary<string, object?>(StringComparer.Ordinal) { ["id"] = interaction.Id };
        switch (KindOf(interaction))
        {
            case InteractionKind.Approval:
            case InteractionKind.Confirm:
                switch (reply.Decision)
                {
                    case InteractionDecision.Approve:
                        body["allow"] = true;
                        return body;
                    case InteractionDecision.Reject:
                        body["allow"] = false;
                        return body;
                    default:
                        throw Refused();
                }

            case InteractionKind.Select:
                if (reply.Decision == InteractionDecision.Cancel)
                {
                    body["cancelled"] = true;
                    return body;
                }
                if (reply.Decision != InteractionDecision.Choose) throw Refused();
                var chosen = reply.Value ?? throw new PerchException("请选择一个选项。");
                if (!Options(interaction).Contains(chosen, StringComparer.Ordinal))
                    throw new PerchException("该选项已不在请求中，请同步会话后重试。");
                body["value"] = chosen;
                return body;

            case InteractionKind.FreeText:
                if (reply.Decision == InteractionDecision.Cancel)
                {
                    body["cancelled"] = true;
                    return body;
                }
                if (reply.Decision != InteractionDecision.Choose) throw Refused();
                if (string.IsNullOrWhiteSpace(reply.Value))
                    throw new PerchException("请填写回答，或取消该请求。");
                body["value"] = reply.Value;
                return body;

            case InteractionKind.Question:
            {
                if (reply.Decision != InteractionDecision.Answer) throw Refused();
                var questions = Questions(interaction);
                if (questions.Count == 0)
                    throw new PerchException("该请求已没有可回答的问题，请同步会话后重试。");
                var given = reply.Answers ?? new Dictionary<string, string>(StringComparer.Ordinal);
                var answers = new Dictionary<string, string>(StringComparer.Ordinal);
                foreach (var question in questions)
                {
                    if (!given.TryGetValue(question.Key, out var value) || string.IsNullOrWhiteSpace(value))
                        throw new PerchException("请回答所有问题：" + question.Text);
                    answers[question.Key] = value;
                }
                body["allow"] = true;
                body["answers"] = answers;
                return body;
            }

            case InteractionKind.PlanReview:
                return PlanBody(interaction, reply, body);

            default:
                throw Refused();
        }
    }

    private static Dictionary<string, object?> PlanBody(BridgeInteraction interaction, InteractionReply reply,
        Dictionary<string, object?> body)
    {
        if (interaction.PlanReview is not JsonObject plan)
            throw new PerchException("该请求的计划信息已失效，请同步会话后重试。");
        var revision = Text(plan["revision"]);
        if (string.IsNullOrEmpty(revision))
            throw new PerchException("该请求缺少计划版本，请同步会话后重试。");
        var awaiting = string.Equals(Text(plan["status"]), "awaiting_review", StringComparison.Ordinal);
        var deferred = string.Equals(Text(plan["status"]), "deferred", StringComparison.Ordinal);
        var complete = plan["complete"] is { } flag && flag.GetValueKind() == JsonValueKind.True;

        // The revision pins the answer to the plan this client actually showed.
        body["planRevision"] = revision;
        switch (reply.Decision)
        {
            case InteractionDecision.ResumePlan:
                if (!deferred) throw new PerchException("计划不在暂缓状态，无需继续审批。");
                body["decision"] = "resume";
                body["feedback"] = string.Empty;
                return body;
            case InteractionDecision.ApprovePlan:
            case InteractionDecision.RequestPlanChanges:
            case InteractionDecision.DeferPlan:
                if (!awaiting) throw new PerchException("计划已暂缓，请先继续审批。");
                break;
            default:
                throw Refused();
        }

        switch (reply.Decision)
        {
            case InteractionDecision.ApprovePlan:
                if (!complete) throw new PerchException("尚未收到完整计划，请要求 Agent 补充后再批准。");
                body["decision"] = "approve";
                body["feedback"] = string.Empty;
                return body;
            case InteractionDecision.RequestPlanChanges:
                if (string.IsNullOrWhiteSpace(reply.Feedback)) throw new PerchException("请填写修改意见。");
                body["decision"] = "request_changes";
                body["feedback"] = reply.Feedback!.Trim();
                return body;
            case InteractionDecision.DeferPlan:
                body["decision"] = "defer";
                body["feedback"] = string.Empty;
                return body;
            default:
                throw Refused();
        }
    }

    private static PerchException Refused() =>
        new("这个请求不接受这种答复，请同步会话后查看最新请求。");

    private static string? Text(JsonNode? node) =>
        node is { } value && value.GetValueKind() == JsonValueKind.String ? value.GetValue<string>() : null;

    private static string? LabelOf(JsonNode? node)
    {
        if (node is not { } value) return null;
        if (value.GetValueKind() == JsonValueKind.String) return value.GetValue<string>();
        if (value is JsonObject obj)
            foreach (var key in new[] { "label", "name", "title", "display", "optionId" })
            {
                var label = Text(obj[key]);
                if (!string.IsNullOrWhiteSpace(label)) return label;
            }
        return value.ToJsonString();
    }
}
