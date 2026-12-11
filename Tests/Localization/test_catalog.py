import importlib.util
from pathlib import Path
import tempfile
import unittest

root = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('catalog', root / 'scripts/check-localization.py')
catalog = importlib.util.module_from_spec(spec)
spec.loader.exec_module(catalog)


class CatalogChecks(unittest.TestCase):
    def parse(self, contents):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'Localizable.strings'
            path.write_text(contents)
            return catalog.table_entries(path)

    def test_rejects_interpolation_type_change(self):
        with self.assertRaises(ValueError):
            self.parse('"%lld 个 SSH" = "%@ SSH";')

    def test_rejects_duplicate_key(self):
        with self.assertRaises(ValueError):
            self.parse('"工作台" = "Workspace";\n"工作台" = "Other";')

    def test_positional_reordering_preserves_types(self):
        self.parse('"%@ has %lld" = "%2$lld for %1$@";')

    def test_shipped_languages_have_matching_keys(self):
        self.assertEqual(set(catalog.table_entries(catalog.EN_TABLE)),
                         set(catalog.table_entries(catalog.ZH_TABLE)))


class CarriedKeyChecks(unittest.TestCase):
    """A table key used as a plain String is only safe when the place that shows
    it looks it up; the scanner has to tell those two positions apart."""

    KEYS = {'工作台', '已修改', '会话'}

    def carried(self, source, funcs=None, members=None, inits=None):
        signatures = (funcs or {}, members or {}, inits or {})
        spans = catalog.lookup_spans(source, *signatures)
        return catalog.carried_in(source, self.KEYS, spans, 'Example.swift')

    def test_lookup_call_argument_is_not_carried(self):
        self.assertEqual(self.carried('Text("工作台")'), [])
        self.assertEqual(self.carried('L(key: "工作台")'), [])

    def test_verbatim_argument_is_carried(self):
        self.assertEqual(self.carried('Text(verbatim: "工作台")'), [('工作台', 'Example.swift', 1, False)])

    def test_plain_string_value_is_carried(self):
        found = self.carried('let title = "工作台"')
        self.assertEqual([(key, number, marked) for key, _, number, marked in found], [('工作台', 1, False)])

    def test_data_that_is_not_a_table_key_is_left_alone(self):
        self.assertEqual(self.carried('let symbol = "wifi.exclamationmark"'), [])

    def test_lookup_typed_parameter_is_not_carried(self):
        funcs = {'row': [[('title', 'LocalizedStringKey'), ('id', 'String')]]}
        self.assertEqual(self.carried('row(title: "工作台", id: "sidebar.sessions")', funcs=funcs), [])

    def test_string_parameter_still_carries(self):
        funcs = {'row': [[('title', 'String')]]}
        self.assertEqual(len(self.carried('row(title: "工作台")', funcs=funcs)), 1)

    def test_memberwise_init_lookup_parameter_is_not_carried(self):
        members = {'SidebarSection': [('title', 'LocalizedStringKey'), ('id', 'String')]}
        self.assertEqual(self.carried('SidebarSection(title: "工作台", id: "sidebar.sessions")', members=members), [])

    def test_unlabelled_init_parameter_is_not_carried(self):
        inits = {'Panel': [[(None, 'LocalizedStringKey'), ('id', 'String')]]}
        self.assertEqual(self.carried('Panel("工作台", id: "sidebar.sessions")', inits=inits), [])

    def test_declared_lookup_type_is_not_carried(self):
        self.assertEqual(self.carried('private var title: LocalizedStringKey { "工作台" }'), [])

    def test_lookup_return_type_is_not_carried(self):
        self.assertEqual(self.carried('private var title: LocalizedStringKey {\n    return "工作台"\n}'), [])
        self.assertEqual(self.carried('func pair() -> (label: LocalizedStringKey, text: String) {\n    return ("工作台", "")\n}'), [])

    def test_marks_exempt_or_declare_a_carried_key(self):
        self.assertEqual(self.carried('let title = "工作台"  // l10n-ignore'), [])
        self.assertEqual(self.carried('let title = "工作台"  // l10n-key'),
                         [('工作台', 'Example.swift', 1, True)])

    def test_comment_text_is_not_scanned(self):
        self.assertEqual(self.carried('// "工作台" stays a comment'), [])

    def test_interpolated_lookup_inside_a_string_is_not_carried(self):
        self.assertEqual(self.carried('Text("\\(L("工作台"))")'), [])

    def test_sources_carry_no_unmarked_table_key(self):
        keys = {catalog.normalize(key) for key in catalog.table_entries(catalog.EN_TABLE)}
        funcs, members, inits = catalog.swift_signatures()
        unmarked = [(rel, number, key) for key, rel, number, marked
                    in catalog.carried_literals(keys, funcs, members, inits) if not marked]
        self.assertEqual(unmarked, [])


if __name__ == '__main__':
    unittest.main()
