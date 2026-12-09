"""Tests for the standalone verification checks."""
import os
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
