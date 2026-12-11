"""Execute the real Qoder worker against a local SDK contract stub; never call a model."""
import base64, json, os, pathlib, queue, shutil, subprocess, tempfile, threading, unittest

# The stub records what the worker handed the SDK and then projects the streamed
# user message back the way the CLI does, so a replay that reached the bridge
# would show up here.
STUB = '''import {writeFileSync} from 'node:fs';
export function qodercliAuth() { return {kind:'fixture'}; }
export function query({prompt}) {
  const capture = {type: typeof prompt, messages: []};
  const consume = async () => {
    if (typeof prompt === 'string') capture.messages.push({string: prompt});
    else for await (const message of prompt) capture.messages.push(message);
    writeFileSync(process.env.QODER_CAPTURE, JSON.stringify(capture));
  };
  return {
    interrupt: async () => {},
    async *[Symbol.asyncIterator]() {
      await consume();
      yield {type:'user', message:{role:'user', content:[{type:'text', text:'replayed'}]},
             parent_tool_use_id:null, uuid:'u1', session_id:'qoder-1', isReplay:true};
      yield {type:'assistant', message:{role:'assistant', content:[{type:'text', text:'ok'}]},
             parent_tool_use_id:null, uuid:'a1', session_id:'qoder-1'};
      yield {type:'result', subtype:'success', uuid:'r1', session_id:'qoder-1'};
    }
  };
}
'''

@unittest.skipUnless(shutil.which('node'), 'Node is required for the SDK worker contract')
class QoderAttachmentWorkerTests(unittest.TestCase):
    def setUp(self):
        self.folder=tempfile.TemporaryDirectory(); self.addCleanup(self.folder.cleanup)
        root=pathlib.Path(self.folder.name)
        shutil.copy2(pathlib.Path(__file__).with_name('qoder-worker.mjs'),root/'worker.mjs')
        sdk=root/'node_modules/@qodercn-ai/qodercn-agent-sdk'; sdk.mkdir(parents=True)
        (sdk/'package.json').write_text('{"type":"module","exports":"./index.mjs"}')
        (sdk/'index.mjs').write_text(STUB)
        self.capture=root/'capture.json'
        self.shot=root/'shot.png'; self.shot.write_bytes(b'\x89PNG\r\n')
        self.notes=root/'notes.txt'; self.notes.write_text('notes')
        self.process=subprocess.Popen(['node',str(root/'worker.mjs'),json.dumps({'binary':'fixture','cwd':str(root)})],
            stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,
            env={**os.environ,'QODER_CAPTURE':str(self.capture)})
        self.addCleanup(self.close)
        self.events=queue.Queue()
        def read():
            for line in self.process.stdout: self.events.put(json.loads(line))
        threading.Thread(target=read,daemon=True).start()
        self.assertEqual(self.wait('ready')['type'],'ready')
    def close(self):
        self.process.terminate(); self.process.communicate(timeout=5)
    def send(self,value):
        self.process.stdin.write(json.dumps(value)+'\n'); self.process.stdin.flush()
    def wait(self,kind):
        while True:
            value=self.events.get(timeout=10)
            if value['type']==kind: return value
    def turn(self, body):
        """Send one prompt and return every event the worker emitted for it."""
        self.send({'type':'prompt','id':'turn-1',**body})
        emitted=[]
        while True:
            value=self.events.get(timeout=10)
            emitted.append(value)
            if value['type']=='agent_end': return emitted
    def captured(self):
        return json.loads(self.capture.read_text())
    def test_images_ride_the_prompt_and_other_files_become_path_notes(self):
        self.turn({'message':'描述这张图','attachments':[
            {'name':'shot.png','mediaType':'image/png','path':str(self.shot)},
            {'name':'notes.txt','mediaType':'text/plain','path':str(self.notes)}]})
        capture=self.captured()
        # A string prompt is itself a one-message stream inside the SDK, so this is
        # the same path a plain prompt takes — only the content differs.
        self.assertNotEqual(capture['type'],'string')
        self.assertEqual(len(capture['messages']),1)
        message=capture['messages'][0]
        self.assertEqual(message['type'],'user')
        self.assertEqual(message['message']['role'],'user')
        self.assertIsNone(message['parent_tool_use_id'])
        content=message['message']['content']
        self.assertEqual(content[0],{'type':'image','source':{'type':'base64','media_type':'image/png',
            'data':base64.b64encode(b'\x89PNG\r\n').decode('ascii')}})
        self.assertEqual(content[1]['type'],'text')
        self.assertIn('描述这张图',content[1]['text'])
        self.assertIn('notes.txt',content[1]['text'])
        self.assertIn(str(self.notes),content[1]['text'])
    def test_prompt_without_attachments_stays_a_string(self):
        self.turn({'message':'你好'})
        capture=self.captured()
        self.assertEqual(capture['type'],'string')
        self.assertEqual(capture['messages'],[{'string':'你好'}])
    def test_unknown_image_type_degrades_to_a_path_note(self):
        self.turn({'message':'看这个','attachments':[
            {'name':'diagram.svg','mediaType':'image/svg+xml','path':str(self.notes)}]})
        content=self.captured()['messages'][0]['message']['content']
        self.assertEqual([block['type'] for block in content],['text'])
        self.assertIn('diagram.svg',content[0]['text'])
        self.assertIn(str(self.notes),content[0]['text'])
    def test_replayed_messages_never_reach_the_bridge(self):
        emitted=self.turn({'message':'描述这张图','attachments':[
            {'name':'shot.png','mediaType':'image/png','path':str(self.shot)}]})
        self.assertEqual([value['type'] for value in emitted],['agent_start','assistant','result','agent_end'])
        self.assertFalse([value for value in emitted if value.get('isReplay')])
        # A replay still names the session to resume, so dropping it must not cost
        # the resume id.
        self.assertEqual(emitted[-1]['resume'],'qoder-1')
