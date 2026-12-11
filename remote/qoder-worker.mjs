import {readFileSync} from 'node:fs';
import readline from 'node:readline';
const cfg = JSON.parse(process.argv[2]);
const sdk = await import(cfg.sdk ?? '@qodercn-ai/qodercn-agent-sdk');
const emit = value => process.stdout.write(JSON.stringify(value) + '\n');

if (cfg.operation === 'catalog') {
  const daemon = await sdk.startDaemon({
    auth: sdk.qodercliAuth(), cwd: cfg.cwd,
    pathToQoderCLIExecutable: cfg.binary, initializeTimeoutMs: 45000
  });
  try {
    const account = cfg.accountScoped ? await daemon.accountInfo() : {};
    const uid = typeof account.userId === 'string' && account.userId ? account.userId : undefined;
    emit({type:'models', models:await daemon.getModels({fetchStrategy:'live', ...(uid ? {uid} : {})})});
  } finally {
    await daemon.stop();
  }
} else {
  let active, activeTurn, resume = cfg.resume, pending = new Map();
  readline.createInterface({input: process.stdin}).on('line', async line => {
    let cmd;
    try {
      cmd = JSON.parse(line);
      if (cmd.type === 'abort') {
        const target = active;
        if (target && cmd.turnId === activeTurn) {
          await target.interrupt();
          if (active === target) emit({type:'stop_ack', turnId:cmd.turnId});
        }
        return;
      }
      if (cmd.type === 'answer') { pending.get(cmd.id)?.(cmd); pending.delete(cmd.id); return; }
      if (cmd.type !== 'prompt' || active) throw new Error('会话正在运行');
      activeTurn = cmd.id;
      const permissionMode = cmd.permissionMode ?? 'default';
      const model = cmd.model ?? cfg.model;
      const parameters = {
        ...(cmd.contextWindow ? {contextWindow:cmd.contextWindow} : {}),
        ...(cmd.thinking ? {reasoningEffort:cmd.thinking} : {}),
        ...(cmd.outerProvider ? {outerProvider:cmd.outerProvider} : {})
      };
      const attachments = Array.isArray(cmd.attachments) ? cmd.attachments : [];
      let prompt = cmd.message;
      if (attachments.length) {
        const content = [];
        let note = '';
        for (const a of attachments) {
          // The SDK takes any media_type; the CLI and the model behind it decide
          // what they can read, so only the image types a Claude-compatible input
          // is known to accept ride as blocks and everything else is a path the
          // agent can open with its own tools.
          if (/^image\/(png|jpeg|gif|webp)$/.test(a.mediaType || ''))
            content.push({type:'image', source:{type:'base64', media_type:a.mediaType, data:readFileSync(a.path).toString('base64')}});
          else note += `\n[Attached file ${a.name} is saved at ${a.path}; inspect it with the Read tool.]`;
        }
        content.push({type:'text', text: cmd.message + note});
        // Image blocks only travel through streaming input, and the SDK turns a
        // string prompt into exactly this one-message stream, so a prompt with
        // attachments takes the path a plain prompt always took. The CLI projects
        // the streamed message back as a replay; the loop below drops replays
        // because the bridge already recorded the prompt with its attachment names.
        prompt = (async function* () { yield {type:'user', message:{role:'user', content}, parent_tool_use_id:null}; })();
      }
      active = sdk.query({prompt, options: {
        auth: sdk.qodercliAuth(), pathToQoderCLIExecutable: cfg.binary, cwd: cfg.cwd,
        permissionMode, includePartialMessages: true, resume,
        ...(permissionMode === 'bypassPermissions' ? {allowDangerouslySkipPermissions: true} : {}),
        ...(model ? {
          model,
          resolveModel: ({purpose}) => ['main','plan'].includes(purpose)
            ? {model, ...(Object.keys(parameters).length ? {parameters} : {})}
            : undefined
        } : {}),
        canUseTool: async (name, input, context) => {
          const id = context.toolUseID;
          const answer = await new Promise(resolve => {
            pending.set(id, resolve);
            context.signal.addEventListener('abort', () => {pending.delete(id); emit({type:'interaction_cancel', id}); resolve({allow:false});}, {once:true});
            emit({type:'interaction', id, name, input, title:context.title, description:context.description});
          });
          if (!answer.allow) return {behavior:'deny', message:'用户拒绝此次操作', toolUseID:id};
          return {behavior:'allow', updatedInput: name === 'AskUserQuestion' ? {...input, answers:answer.answers} : input, toolUseID:id};
        }
      }});
      emit({type:'agent_start'});
      try {
        for await (const message of active) {
          if (message.session_id) resume = message.session_id;
          // A replay is input this worker already sent, projected back by the CLI.
          if (message.isReplay) continue;
          emit(message);
        }
      } catch (error) {emit({type:'worker_error', message:error.message});}
      finally {active = null; activeTurn = null; pending.clear(); emit({type:'agent_end', resume});}
    } catch (error) {
      emit({type:'worker_error', message:error.message});
      if (cmd?.type === 'prompt' && !active) emit({type:'agent_end', resume});
    }
  });
  emit({type:'ready'});
}
