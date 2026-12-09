"""Tests for the standalone verification checks."""
import os
import re
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
CHECKS = ROOT / 'tools/checks'

def run(name, *args, cwd=None):
    return subprocess.run(['python3', str(CHECKS / (name + '.py')), *map(str, args)], cwd=cwd or ROOT, capture_output=True, text=True)

class LogTests(unittest.TestCase):
    def test_log_cases(self):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            allow = directory / 'allow.txt'
            allow.write_text('')
            self.assertNotEqual(run('godot_logs', '--logs', directory, '--allowlist', allow).returncode, 0)
            log = directory / 'test.log'
            log.write_text('All fine\n')
            self.assertEqual(run('godot_logs', '--logs', directory, '--allowlist', allow).returncode, 0)
            for text in ['push_error: fault', 'ERROR: fault', 'SCRIPT ERROR: fault', 'WARNING: fault']:
                log.write_text(text + '\n')
                self.assertNotEqual(run('godot_logs', '--logs', directory, '--allowlist', allow).returncode, 0)
            allow.write_text('test.log | WARNING: fault | expected fixture\n')
            self.assertEqual(run('godot_logs', '--logs', directory, '--allowlist', allow, '--strict-allowlist').returncode, 0)
            allow.write_text('test.log | WARNING: fault |\n')
            self.assertNotEqual(run('godot_logs', '--logs', directory, '--allowlist', allow).returncode, 0)
            allow.write_text('test.log | unused | fixture\n')
            self.assertNotEqual(run('godot_logs', '--logs', directory, '--allowlist', allow, '--strict-allowlist').returncode, 0)

class WorkflowLoggingTests(unittest.TestCase):
    def _command(self, workflow):
        import re
        return next(line.strip()[5:] for line in workflow.splitlines()
                    if re.match(r'\s*run: python3 -m unittest tests/.*tee ', line))

    def test_workflow_has_no_process_substitution_logging(self):
        workflow = (ROOT / '.github/workflows/validation.yml').read_text()
        self.assertNotIn('>(', workflow)
        self.assertNotIn('${LOG_DIR:-', workflow)

    def test_step_propagates_command_and_tee_failures(self):
        workflow = (ROOT / '.github/workflows/validation.yml').read_text()
        command = self._command(workflow)
        # The workflow default shell is bash -eo pipefail {0}; emulate it with -c.
        with tempfile.TemporaryDirectory() as temp:
            fake = Path(temp) / 'python3'
            fake.write_text('#!/bin/bash\nexit "$TEST_EXIT"\n')
            fake.chmod(0o755)
            logs = Path(temp) / 'logs'
            logs.mkdir()
            cases = [
                ('ok', 0, str(logs), 0),
                ('command-failure', 7, str(logs), 7),
                ('missing-log-dir', 0, str(Path(temp) / 'missing'), None),
                ('unset-log-dir', 0, None, None),
                ('command-failure-unset-log-dir', 7, None, None),
            ]
            for label, exit_code, log_dir, expected in cases:
                for launcher in (False, True):
                    with self.subTest(label=label, pipefail_c=launcher):
                        env = os.environ.copy()
                        env.update(PATH=temp + os.pathsep + env['PATH'], TEST_EXIT=str(exit_code))
                        if log_dir is None:
                            env.pop('LOG_DIR', None)
                        else:
                            env['LOG_DIR'] = log_dir
                        argv = ['bash', '-o', 'pipefail', '-c', command] if launcher else ['bash', '-eo', 'pipefail', '-c', command]
                        result = subprocess.run(argv, env=env, capture_output=True)
                        if expected is None:
                            self.assertNotEqual(result.returncode, 0, (result.stdout, result.stderr))
                        else:
                            self.assertEqual(result.returncode, expected, result.stderr)

def _extract_run(workflow, step_name):
    """Return the literal-block run script for a named workflow step."""
    marker = '- name: ' + step_name
    start = workflow.index(marker)
    run_match = re.search(r'^\s*run: \|\s*$', workflow[start:], flags=re.MULTILINE)
    assert run_match is not None, f'step {step_name!r} has no literal run block'
    block = workflow[start + run_match.end():]
    lines = block.splitlines()
    collected = []
    indent = None
    for line in lines:
        if not line.strip():
            collected.append('')
            continue
        stripped = line.lstrip()
        line_indent = len(line) - len(stripped)
        if indent is None:
            indent = line_indent
        if line_indent < indent:
            break
        collected.append(line[indent:])
    script = '\n'.join(collected).rstrip('\n')
    assert script.strip(), f'step {step_name!r} run block is empty'
    return script + '\n'


def _write_executable(path, text):
    path.write_text(text)
    path.chmod(0o755)


class GodotStepScriptTests(unittest.TestCase):
    """Exercise the extracted import/smoke scripts with fake engines.

    Scripts are parsed out of validation.yml, never copied into this
    file, so editing the workflow edits what is tested.
    """

    def _script(self, step_name):
        workflow = (ROOT / '.github/workflows/validation.yml').read_text()
        return _extract_run(workflow, step_name)

    def _import_shim(self, temp_name):
        tool_dir = Path(self._temp) / temp_name
        tool_dir.mkdir()
        self._tools.append(tool_dir)
        return tool_dir

    def _run_extract(self, script, env_extra, cwd=None):
        env = os.environ.copy()
        env.pop('LOG_DIR', None)
        env.update(env_extra)
        env['PATH'] = os.pathsep.join([str(d) for d in reversed(self._tools)] + [env['PATH']])
        return subprocess.run(['bash', '-eo', 'pipefail', '-c', script],
                              env=env, cwd=cwd or self._temp, capture_output=True, text=True)

    def setUp(self):
        self._temp = tempfile.mkdtemp()
        self.addCleanup(lambda: __import__('shutil').rmtree(self._temp, ignore_errors=True))
        self._tools = []

    def _fake_godot(self, tool_dir, exit_code, output, ignore_pipe=False):
        script = "#!/bin/bash\n"
        if ignore_pipe:
            script += "trap '' PIPE\n"
        if output:
            script += "printf '%s\\n' " + ' '.join("'" + _shell_quote(line) + "'" for line in output) + "\n"
        script += f'exit {exit_code}\n'
        _write_executable(tool_dir / 'godot', script)

    def _fake_timeout(self, tool_dir, exit_code):
        # timeout's argument order in the smoke step is:
        # timeout --signal=INT --kill-after=3s 8s godot --headless --path .
        # Run the wrapped command (everything from godot onwards), then
        # report the configured ceiling status unless the command failed.
        script = (
            '#!/bin/bash\n'
            'while [ $# -gt 0 ]; do\n'
            '  case "$1" in\n'
            '    godot|godot4.3) break ;;\n'
            '    *) shift ;;\n'
            '  esac\n'
            'done\n'
            'if [ $# -gt 0 ]; then\n'
            '  "$@"\n'
            '  inner=$?\n'
            '  if [ "$inner" -ne 0 ]; then exit "$inner"; fi\n'
            'fi\n'
            f'exit {exit_code}\n'
        )
        _write_executable(tool_dir / 'timeout', script)

    def test_runtime_smoke_exit_statuses_and_tee(self):
        script = self._script('Runtime smoke check')
        logs = Path(self._temp) / 'logs'
        logs.mkdir()
        cases = [
            # label, godot exit, godot output, timeout exit, subclass
            ('clean-0', 0, ['all fine'], 0, 0),
            ('timeout-124', 0, ['still running'], 124, 0),
            ('timeout-124-explicit', 124, ['still running'], 124, 0),
            ('godot-failure-3', 3, ['boom'], 0, 3),
            ('error-log', 0, ['ERROR: simulated failure'], 0, 1),
            ('runtime-done-marker', 0, ['Runtime done.'], 0, 0),
            ('script-error-log', 0, ['SCRIPT ERROR: simulated'], 0, 1),
            ('parse-error-log', 0, ['Parse Error: simulated'], 0, 1),
        ]
        for label, godot_exit, output, timeout_exit, expected in cases:
            with self.subTest(label=label):
                tool_dir = self._import_shim('bin-' + re.sub(r'[^a-z0-9-]', '-', label))
                self._fake_godot(tool_dir, godot_exit, output)
                self._fake_timeout(tool_dir, timeout_exit)
                result = self._run_extract(script, {'LOG_DIR': str(logs)})
                if expected == 0:
                    self.assertEqual(result.returncode, 0, (result.stdout, result.stderr))
                else:
                    self.assertEqual(result.returncode, expected, (result.stdout, result.stderr))

        # godot 0 is wrapped by the fake timeout so the status seen by
        # the step is the timeout status (0 or 124 for the pass cases).

    def test_runtime_smoke_tee_failure_fails(self):
        script = self._script('Runtime smoke check')
        for label, timeout_exit in (('godot-zero', 0), ('timeout-124', 124)):
            with self.subTest(label=label):
                tool_dir = self._import_shim('tee-' + label)
                # godot ignores SIGPIPE and exits 0, and the fake timeout
                # reports 0 or 124, so only the tee check can fail the step.
                self._fake_godot(tool_dir, 0, ['all fine'], ignore_pipe=True)
                self._fake_timeout(tool_dir, timeout_exit)
                missing = Path(self._temp) / ('missing-' + label)
                result = self._run_extract(script, {'LOG_DIR': str(missing)})
                self.assertNotEqual(result.returncode, 0, (result.stdout, result.stderr))
                self.assertIn('Runtime smoke check failed to write its log', result.stderr)
                self.assertFalse(missing.exists())

    def test_import_tee_failure_and_error_log_fails(self):
        script = self._script('Native import and parse check')
        logs = Path(self._temp) / 'import-logs'
        logs.mkdir()
        clean_dir = self._import_shim('import-clean')
        self._fake_godot(clean_dir, 0, ['import clean'])
        result = self._run_extract(script, {'LOG_DIR': str(logs)})
        self.assertEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertTrue((logs / 'import.log').is_file())

        error_dir = self._import_shim('import-error')
        self._fake_godot(error_dir, 0, ['ERROR: simulated failure'])
        result = self._run_extract(script, {'LOG_DIR': str(logs)})
        self.assertEqual(result.returncode, 1, (result.stdout, result.stderr))

        fail_dir = self._import_shim('import-exit')
        self._fake_godot(fail_dir, 9, ['failed'])
        result = self._run_extract(script, {'LOG_DIR': str(logs)})
        self.assertEqual(result.returncode, 9, (result.stdout, result.stderr))

        tee_dir = self._import_shim('import-tee')
        # godot ignores SIGPIPE and exits 0, so only the tee check can fail.
        self._fake_godot(tee_dir, 0, ['all fine'], ignore_pipe=True)
        missing = Path(self._temp) / 'missing-import'
        result = self._run_extract(script, {'LOG_DIR': str(missing)})
        self.assertNotEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertIn('Godot import failed to write its log', result.stderr)


def _shell_quote(text):
    return text.replace("'", "'\\''")


class RepoTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.repo = Path(self.temp.name)
        self.git('init', '-q')
        self.git('config', 'user.email', 'fixture@example.invalid')
        self.git('config', 'user.name', 'Fixture')
    def git(self, *args):
        return subprocess.run(['git', *args], cwd=self.repo, check=True, capture_output=True)
    def write(self, name, content):
        p = self.repo / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content)
    def test_boundary(self):
        self.write('export_presets.cfg', 'exclude_filter="assets/source/*"\n')
        self.write('level.tscn', '[node name="test"]\n')
        self.git('add', '.')
        self.assertEqual(run('asset_boundary', cwd=self.repo).returncode, 0)
        self.write('new_scene.tscn', '[ext_resource path="res://assets/source/model.glb"]\n')
        self.assertNotEqual(run('asset_boundary', cwd=self.repo).returncode, 0)
        (self.repo / 'new_scene.tscn').unlink()
        self.write('model.import', 'source_file="res://docs/art/image.png"\n')
        self.git('add', 'model.import')
        self.assertNotEqual(run('asset_boundary', cwd=self.repo).returncode, 0)
    def test_lfs(self):
        if subprocess.run(['git', 'lfs', 'version'], capture_output=True).returncode:
            self.skipTest('git-lfs unavailable')
        self.write('.gitattributes', '*.glb filter=lfs\n')
        self.write('test.glb', 'version https://git-lfs.github.com/spec/v1\noid sha256:' + '0'*64 + '\nsize 12\n')
        self.git('add', '.gitattributes')
        oid = self.git('hash-object', '-w', '--no-filters', 'test.glb').stdout.decode().strip()
        self.git('update-index', '--add', '--cacheinfo', '100644', oid, 'test.glb')
        self.git('commit', '-qm', 'fixture')
        self.assertNotEqual(run('lfs_pointers', cwd=self.repo).returncode, 0)
        self.write('test.glb', 'runtime payload')
        self.assertEqual(run('lfs_pointers', cwd=self.repo).returncode, 0)
        oid = self.git('hash-object', '-w', '--no-filters', 'test.glb').stdout.decode().strip()
        self.git('update-index', '--add', '--cacheinfo', '100644', oid, 'test.glb')
        self.git('commit', '-qm', 'raw')
        self.assertNotEqual(run('lfs_pointers', cwd=self.repo).returncode, 0)
        self.write('unfiltered.txt', 'version https://git-lfs.github.com/spec/v1\noid sha256:' + '1'*64 + '\nsize 12\n')
        self.git('add', 'unfiltered.txt')
        self.git('commit', '-qm', 'unfiltered pointer')
        result = run('lfs_pointers', cwd=self.repo)
        self.assertIn('unfiltered.txt', result.stdout)
    def test_provenance(self):
        # The baseline is located alongside the executable; exercise a private copy.
        script_dir = self.repo / 'checks'
        script_dir.mkdir()
        script = script_dir / 'asset_provenance.py'
        script.write_text((CHECKS / 'asset_provenance.py').read_text())
        baseline = script_dir / 'provenance_baseline.txt'
        baseline.write_text('')
        self.write('fixture', 'base')
        self.git('add', 'fixture')
        self.git('commit', '-qm', 'base')
        self.write('assets/exports/example/thing.glb', 'payload')
        self.git('add', 'assets')
        def check():
            return subprocess.run(['python3', str(script), '--base', 'HEAD'], cwd=self.repo, capture_output=True).returncode
        self.assertNotEqual(check(), 0)
        self.write('docs/art/example/PROVENANCE.md', 'Example source.\n')
        self.git('add', 'docs')
        self.assertEqual(check(), 0)
        baseline.write_text('assets/exports/example/thing.glb # stale\n')
        self.assertNotEqual(check(), 0)

    def test_provenance_baseline_against_base(self):
        script = self.repo / 'tools/checks/asset_provenance.py'
        script.parent.mkdir(parents=True)
        script.write_text((CHECKS / 'asset_provenance.py').read_text())
        baseline = script.with_name('provenance_baseline.txt')
        asset = 'assets/exports/example/thing.glb'
        self.write(asset, 'payload')
        self.git('add', 'assets')
        self.git('commit', '-qm', 'base without baseline')
        baseline.write_text(asset + '\n')
        def check(base='HEAD'):
            return subprocess.run(['python3', str(script), '--base', base], cwd=self.repo, capture_output=True, text=True)
        self.assertEqual(check().returncode, 0)
        self.git('add', 'tools/checks/provenance_baseline.txt')
        self.git('commit', '-qm', 'base with baseline')
        new_asset = 'assets/exports/example/new.glb'
        self.write(new_asset, 'payload')
        self.git('add', new_asset)
        baseline.write_text(asset + '\n' + new_asset + '\n')
        result = check()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('added provenance baseline entry', result.stdout)
        baseline.write_text(asset + '\n')
        self.assertIn('missing provenance', check().stdout)
        (self.repo / asset).unlink()
        self.git('rm', '-q', asset)
        self.git('rm', '-q', '--cached', new_asset)
        baseline.write_text('')
        self.assertEqual(check().returncode, 0)
        self.assertIn('Cannot resolve base ref', check('missing-ref').stdout)


class RealRepositoryTests(unittest.TestCase):
    def test_asset_checks(self):
        lfs = run('lfs_pointers')
        if 'runtime LFS file is empty or a pointer' in lfs.stdout:
            self.skipTest('runtime LFS files are not checked out')
        for check in ('asset_boundary', 'lfs_pointers', 'asset_provenance'):
            with self.subTest(check=check):
                result = run(check)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
    def test_logs(self):
        with tempfile.TemporaryDirectory() as temp:
            Path(temp, 'clean.log').write_text('Godot clean output\n')
            result = run('godot_logs', '--logs', temp, '--strict-allowlist')
            self.assertEqual(result.returncode, 0, result.stdout)

if __name__ == '__main__':
    unittest.main()
