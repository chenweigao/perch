import importlib.util
import json
from pathlib import Path
import unittest

root = Path(__file__).resolve().parents[2]


def load(name, relative):
    spec = importlib.util.spec_from_file_location(name, root / relative)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


surface = load('provider_surface', 'scripts/provider_surface.py')
check = load('check_provider_versions', 'scripts/check-provider-versions.py')
MANIFEST = json.loads((root / 'remote/provider-manifests.json').read_text(encoding='utf-8'))
CLAUDE = MANIFEST['providers']['claude']
WORKER = (root / 'remote/claude-worker.mjs').read_text(encoding='utf-8')


class PinChecks(unittest.TestCase):
    """A pin that no longer matches the verified artifact must name the package."""

    def test_drift_names_the_package_and_both_versions(self):
        problem = check.pin_problem('claude', CLAUDE, {'@anthropic-ai/claude-agent-sdk': '0.3.301'})
        self.assertIn('@anthropic-ai/claude-agent-sdk', problem)
        self.assertIn('0.3.301', problem)
        self.assertIn('0.3.302', problem)
        self.assertIn('generate-provider-manifests.py', problem)

    def test_matching_pin_is_quiet(self):
        self.assertIsNone(check.pin_problem('claude', CLAUDE, {'@anthropic-ai/claude-agent-sdk': '0.3.302'}))

    def test_dropped_pin_is_reported(self):
        problem = check.pin_problem('claude', CLAUDE, {})
        self.assertIn('remote/package.json', problem)


class SurfaceChecks(unittest.TestCase):
    """The surface the worker uses is compared with what the pin was verified on."""

    def test_new_option_names_the_package(self):
        problems = check.surface_problems('claude', CLAUDE, WORKER + '\n// query({prompt, options: {brandNewOption: 1}})\n')
        self.assertEqual(len(problems), 1)
        self.assertIn('brandNewOption', problems[0])
        self.assertIn('@anthropic-ai/claude-agent-sdk@0.3.302', problems[0])

    def test_stale_option_is_reported(self):
        entry = json.loads(json.dumps(CLAUDE))
        entry['surface']['options'].append('retiredOption')
        problems = check.surface_problems('claude', entry, WORKER)
        self.assertEqual(len(problems), 1)
        self.assertIn('retiredOption', problems[0])

    def test_new_extra_field_names_the_package(self):
        entry = json.loads(json.dumps(CLAUDE))
        entry['extras']['canUseToolContext'].remove('agentID')
        problems = check.surface_problems('claude', entry, WORKER)
        self.assertEqual(len(problems), 1)
        self.assertIn('agentID', problems[0])

    def test_verified_worker_is_quiet(self):
        self.assertEqual(check.surface_problems('claude', CLAUDE, WORKER), [])


class AcpChecks(unittest.TestCase):
    def test_method_outside_the_recorded_protocol_names_the_schema_package(self):
        entry = dict(MANIFEST['providers']['kimi'])
        problems = check.acp_problems('kimi', entry, entry['acpMethods'] + ['session/teleport'], MANIFEST['acp'])
        self.assertTrue(any('session/teleport' in problem and '@agentclientprotocol/sdk' in problem
                            for problem in problems))

    def test_method_not_verified_against_the_cli_names_the_cli(self):
        entry = dict(MANIFEST['providers']['kimi'])
        entry['acpMethods'] = [method for method in entry['acpMethods'] if method != 'session/resume']
        problems = check.acp_problems('kimi', entry, surface.acp_methods(
            (root / 'remote/native-agent-service.py').read_text(encoding='utf-8')), MANIFEST['acp'])
        self.assertTrue(any('session/resume' in problem and '@moonshot-ai/kimi-code' in problem
                            for problem in problems))


class InstallerChecks(unittest.TestCase):
    def setUp(self):
        self.entry = MANIFEST['providers']['dsh']
        self.installer = (root / 'scripts/install-native-service.sh').read_text(encoding='utf-8')

    def test_verified_installer_is_quiet(self):
        self.assertEqual(check.installer_problems(self.entry, self.installer), [])

    def test_changed_import_names_the_package(self):
        problems = check.installer_problems(self.entry, self.installer.replace('deepseek_harness_runtime',
                                                                               'deepseek_runtime'))
        self.assertEqual(len(problems), 1)
        self.assertIn('deepseek-harness-sdk@0.1.5rc1', problems[0])

    def test_runtime_version_mismatch_names_the_package(self):
        entry = json.loads(json.dumps(self.entry))
        entry['runtime']['version'] = '0.1.4rc1'
        problems = check.installer_problems(entry, self.installer)
        self.assertTrue(any('deepseek-harness-runtime-bin' in problem for problem in problems))


class NameChecks(unittest.TestCase):
    def test_package_the_manifest_does_not_verify_is_reported(self):
        problems = check.name_problems({'@moonshot-ai/kimi-code-old'}, MANIFEST)
        self.assertEqual(len(problems), 1)
        self.assertIn('@moonshot-ai/kimi-code-old', problems[0])

    def test_verified_names_are_quiet(self):
        self.assertEqual(check.name_problems(surface.bridge_package_names(), MANIFEST), [])


class ScannerChecks(unittest.TestCase):
    def test_reads_own_keys_and_conditional_spreads(self):
        text = 'options: {cwd: 1, ...(flag ? {model: 2} : {}), resolve: (a, b) => 1}'
        self.assertEqual(surface.object_keys(text, text.index('{'))[0], {'cwd', 'model', 'resolve'})

    def test_skips_the_shapes_inside_hooks_and_can_use_tool(self):
        text = ('options: {hooks: {PostToolUse: [{matcher: 1}]}, '
                'canUseTool: async (name, input, context) => ({behavior: 1})}')
        self.assertEqual(surface.object_keys(text, text.index('{'))[0], {'hooks', 'canUseTool'})

    def test_parameter_lists_are_not_properties(self):
        text = 'options: {cwd: 1, canUseTool: (name, input) => input}'
        self.assertEqual(surface.object_keys(text, text.index('{'))[0], {'cwd', 'canUseTool'})


class RepositoryChecks(unittest.TestCase):
    def test_repository_matches_the_manifest(self):
        sources = {relative: (root / relative).read_text(encoding='utf-8')
                   for relative in {surface.BRIDGE, surface.INSTALLER,
                                    *(entry['source'] for entry in surface.PROVIDERS.values() if entry['source'])}}
        self.assertEqual(check.problems(MANIFEST, surface.package_pins(), sources), [])


if __name__ == '__main__':
    unittest.main()
