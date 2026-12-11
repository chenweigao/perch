using Perch.Core.Protocol;
using Perch.Core.State;

namespace Perch.Core.Tests;

/// The `/answer` body is derived from the request the client holds, never from the button
/// that was pressed: a decision that does not belong to the request's own shape is refused
/// before anything is sent. An approval is only ever `allow` true or false, and only when
/// the reader asked for exactly that.
public class InteractionAnswerTests
{
    private const string CodexApproval = """
        {"id":"codex-request-7","type":"interaction","name":"shell","title":"Codex 请求确认",
         "input":{"command":"rm -rf build/","cwd":"/home/developer/repo","reason":"需要执行命令"}}
        """;

    private const string CodexQuestion = """
        {"id":"codex-request-9","name":"AskUserQuestion","title":"Codex 请求输入",
         "input":{"questions":[{"id":"q1","header":"部署","question":"要不要继续？",
                                "options":[{"label":"继续","description":""},{"label":"先停下","description":""}]}]}}
        """;

    private const string AcpPermission = """
        {"id":"acp-permission-7","method":"select","title":"工具审批","message":"{\"command\":\"ls\"}",
         "options":["允许本次","拒绝"]}
        """;

    private const string OmpConfirm = """
        {"id":"omp-1","type":"extension_ui_request","method":"confirm","title":"确认","message":"确定要继续吗？"}
        """;

    private const string OmpSelect = """
        {"id":"omp-2","type":"extension_ui_request","method":"select","title":"选择",
         "options":[{"label":"选项 A","value":"a"},{"label":"选项 B","value":"b"}]}
        """;

    private const string OmpInput = """
        {"id":"omp-3","type":"extension_ui_request","method":"input","title":"请输入"}
        """;

    private const string PlanReview = """
        {"id":"tool-plan-1","type":"interaction","name":"ExitPlanMode","title":"需要审批计划",
         "input":{"plan":"第一步：改配置"},
         "planReview":{"revision":"rev-1","content":"第一步：改配置","complete":true,
                       "status":"awaiting_review","changed":false}}
        """;

    private static BridgeInteraction Parse(string json) => BridgeJson.Read<BridgeInteraction>(json);

    [Fact]
    public void CodexApprovalIsAllowOrDenyAndNothingElse()
    {
        var interaction = Parse(CodexApproval);
        Assert.Equal(InteractionKind.Approval, InteractionAnswer.KindOf(interaction));

        var allow = InteractionAnswer.Body(interaction, new InteractionReply("codex-request-7", InteractionDecision.Approve));
        Assert.Equal("codex-request-7", allow["id"]);
        Assert.Equal(true, allow["allow"]);
        Assert.False(allow.ContainsKey("cancelled"));
        Assert.False(allow.ContainsKey("value"));
        Assert.False(allow.ContainsKey("answers"));

        var deny = InteractionAnswer.Body(interaction, new InteractionReply("codex-request-7", InteractionDecision.Reject));
        Assert.Equal(false, deny["allow"]);
    }

    [Fact]
    public void AnApprovalRefusesEveryDecisionThatIsNotItsOwn()
    {
        var interaction = Parse(CodexApproval);
        foreach (var decision in new[]
                 {
                     InteractionDecision.Cancel, InteractionDecision.Choose, InteractionDecision.Answer,
                     InteractionDecision.ApprovePlan, InteractionDecision.RequestPlanChanges,
                     InteractionDecision.DeferPlan, InteractionDecision.ResumePlan,
                 })
        {
            Assert.Throws<PerchException>(() =>
                InteractionAnswer.Body(interaction, new InteractionReply("codex-request-7", decision)));
        }
    }

    [Fact]
    public void ADecisionCannotBeAppliedToAnotherRequest()
    {
        var interaction = Parse(CodexApproval);
        Assert.Throws<PerchException>(() =>
            InteractionAnswer.Body(interaction, new InteractionReply("codex-request-8", InteractionDecision.Approve)));
    }

    [Fact]
    public void AQuestionIsAnsweredByTheLabelTheBridgeShows()
    {
        var interaction = Parse(CodexQuestion);
        Assert.Equal(InteractionKind.Question, InteractionAnswer.KindOf(interaction));

        var question = Assert.Single(InteractionAnswer.Questions(interaction));
        Assert.Equal("要不要继续？", question.Key);
        Assert.Equal("部署", question.Header);
        Assert.Equal(new[] { "继续", "先停下" }, question.Options);

        var body = InteractionAnswer.Body(interaction,
            new InteractionReply("codex-request-9", InteractionDecision.Answer,
                Answers: new Dictionary<string, string>(StringComparer.Ordinal)
                {
                    ["要不要继续？"] = "继续",
                    ["已经消失的问题"] = "不该被发送",
                }));

        Assert.Equal(true, body["allow"]);
        var answers = Assert.IsType<Dictionary<string, string>>(body["answers"]);
        Assert.Equal(new[] { "要不要继续？" }, answers.Keys);
        Assert.Equal("继续", answers["要不要继续？"]);
    }

    [Fact]
    public void AQuestionMustBeAnsweredInFull()
    {
        var interaction = Parse(CodexQuestion);
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("codex-request-9", InteractionDecision.Answer)));
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("codex-request-9", InteractionDecision.Answer,
                Answers: new Dictionary<string, string>(StringComparer.Ordinal) { ["要不要继续？"] = "   " })));
        // An approval decision cannot stand in for an answer.
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("codex-request-9", InteractionDecision.Approve)));
    }

    [Fact]
    public void AnAcpPermissionOffersItsOwnOptionsAndCanBeCancelled()
    {
        var interaction = Parse(AcpPermission);
        Assert.Equal(InteractionKind.Select, InteractionAnswer.KindOf(interaction));
        Assert.Equal(new[] { "允许本次", "拒绝" }, InteractionAnswer.Options(interaction));

        var chosen = InteractionAnswer.Body(interaction,
            new InteractionReply("acp-permission-7", InteractionDecision.Choose, "允许本次"));
        Assert.Equal("允许本次", chosen["value"]);
        Assert.False(chosen.ContainsKey("allow"));

        var cancelled = InteractionAnswer.Body(interaction,
            new InteractionReply("acp-permission-7", InteractionDecision.Cancel));
        Assert.Equal(true, cancelled["cancelled"]);

        // An option the request no longer offers is refused here rather than at the bridge.
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("acp-permission-7", InteractionDecision.Choose, "全部允许")));
        // And a permission cannot be granted by an allow body it never asked for.
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("acp-permission-7", InteractionDecision.Approve)));
    }

    [Fact]
    public void AnOmpConfirmIsAllowOrDeny()
    {
        var interaction = Parse(OmpConfirm);
        Assert.Equal(InteractionKind.Confirm, InteractionAnswer.KindOf(interaction));
        Assert.Equal(true, InteractionAnswer.Body(interaction,
            new InteractionReply("omp-1", InteractionDecision.Approve))["allow"]);
        Assert.Equal(false, InteractionAnswer.Body(interaction,
            new InteractionReply("omp-1", InteractionDecision.Reject))["allow"]);
        // The bridge answers a confirm with `confirmed`; cancelling is not a confirm decision.
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("omp-1", InteractionDecision.Cancel)));
    }

    [Fact]
    public void AnOmpSelectReadsObjectOptionsAsLabels()
    {
        var interaction = Parse(OmpSelect);
        Assert.Equal(InteractionKind.Select, InteractionAnswer.KindOf(interaction));
        Assert.Equal(new[] { "选项 A", "选项 B" }, InteractionAnswer.Options(interaction));
        Assert.Equal("选项 B", InteractionAnswer.Body(interaction,
            new InteractionReply("omp-2", InteractionDecision.Choose, "选项 B"))["value"]);
    }

    [Fact]
    public void FreeTextCarriesTheAnswerOrCancels()
    {
        var interaction = Parse(OmpInput);
        Assert.Equal(InteractionKind.FreeText, InteractionAnswer.KindOf(interaction));
        Assert.Equal("改用中文", InteractionAnswer.Body(interaction,
            new InteractionReply("omp-3", InteractionDecision.Choose, "改用中文"))["value"]);
        Assert.Equal(true, InteractionAnswer.Body(interaction,
            new InteractionReply("omp-3", InteractionDecision.Cancel))["cancelled"]);
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("omp-3", InteractionDecision.Choose, "   ")));
    }

    [Fact]
    public void AnUnrecognisedRequestFallsBackToFreeTextLikeTheMacClient()
    {
        var interaction = Parse("""{"id":"x-1","title":"未知请求"}""");
        Assert.Equal(InteractionKind.FreeText, InteractionAnswer.KindOf(interaction));
    }

    [Fact]
    public void APlanReviewPinsTheRevisionAndTheDecision()
    {
        var interaction = Parse(PlanReview);
        Assert.Equal(InteractionKind.PlanReview, InteractionAnswer.KindOf(interaction));

        var approve = InteractionAnswer.Body(interaction, new InteractionReply("tool-plan-1", InteractionDecision.ApprovePlan));
        Assert.Equal("rev-1", approve["planRevision"]);
        Assert.Equal("approve", approve["decision"]);
        Assert.Equal(string.Empty, approve["feedback"]);

        var changes = InteractionAnswer.Body(interaction,
            new InteractionReply("tool-plan-1", InteractionDecision.RequestPlanChanges, Feedback: "  请补充测试  "));
        Assert.Equal("request_changes", changes["decision"]);
        Assert.Equal("请补充测试", changes["feedback"]);

        var defer = InteractionAnswer.Body(interaction, new InteractionReply("tool-plan-1", InteractionDecision.DeferPlan));
        Assert.Equal("defer", defer["decision"]);
    }

    [Fact]
    public void AnIncompletePlanCannotBeApproved()
    {
        var interaction = Parse(PlanReview.Replace("\"complete\":true", "\"complete\":false"));
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("tool-plan-1", InteractionDecision.ApprovePlan)));
        // Deferring still works: it is not an approval.
        Assert.Equal("defer", InteractionAnswer.Body(interaction,
            new InteractionReply("tool-plan-1", InteractionDecision.DeferPlan))["decision"]);
    }

    [Fact]
    public void RequestingPlanChangesNeedsFeedback()
    {
        var interaction = Parse(PlanReview);
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("tool-plan-1", InteractionDecision.RequestPlanChanges)));
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("tool-plan-1", InteractionDecision.RequestPlanChanges, Feedback: "  ")));
    }

    [Fact]
    public void ADeferredPlanCanOnlyBeResumed()
    {
        var interaction = Parse(PlanReview.Replace("\"status\":\"awaiting_review\"", "\"status\":\"deferred\""));
        var resume = InteractionAnswer.Body(interaction, new InteractionReply("tool-plan-1", InteractionDecision.ResumePlan));
        Assert.Equal("resume", resume["decision"]);

        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("tool-plan-1", InteractionDecision.ApprovePlan)));
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("tool-plan-1", InteractionDecision.DeferPlan)));
    }

    [Fact]
    public void APlanReviewRefusesDecisionsThatBelongToOtherRequests()
    {
        var interaction = Parse(PlanReview);
        // The bridge refuses an approval body for a plan; the client refuses it first.
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("tool-plan-1", InteractionDecision.Approve)));
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("tool-plan-1", InteractionDecision.Choose, "approve")));
        // A plan that carries no revision cannot be answered against the plan on screen.
        var withoutRevision = Parse(PlanReview.Replace("\"revision\":\"rev-1\",", string.Empty));
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(withoutRevision,
            new InteractionReply("tool-plan-1", InteractionDecision.ApprovePlan)));
    }

    [Fact]
    public void AQuestionRequestWithoutQuestionsCannotBeAnswered()
    {
        var interaction = Parse("""{"id":"codex-request-9","name":"AskUserQuestion","title":"提问","input":{}}""");
        Assert.Equal(InteractionKind.Question, InteractionAnswer.KindOf(interaction));
        Assert.Throws<PerchException>(() => InteractionAnswer.Body(interaction,
            new InteractionReply("codex-request-9", InteractionDecision.Answer,
                Answers: new Dictionary<string, string>(StringComparer.Ordinal) { ["x"] = "y" })));
    }
}
