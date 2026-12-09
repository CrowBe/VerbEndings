"""Offline tests for the verification status gate."""
import unittest
import contextlib
import io
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
from tools.checks import verify_gate as gate

SHA = 'a' * 40

def validate(**changes):
    result = {'id': 1, 'name': 'validate', 'head_sha': SHA, 'status': 'completed', 'conclusion': 'success'}
    result.update(changes)
    return result

def status(**changes):
    result = {'context': gate.CONTEXT, 'state': 'success', 'description': 'PASS ' + SHA,
              'creator': {'login': 'CrowBe'}, 'created_at': '2026-01-01T00:00:00Z', 'id': 1}
    result.update(changes)
    return result

class GateTests(unittest.TestCase):
    def evaluate(self, statuses, checks=None):
        return gate.evaluate(SHA, statuses, [validate()] if checks is None else checks, {'CrowBe'})[0]
    def test_statuses(self):
        self.assertTrue(self.evaluate([status()]))
        self.assertFalse(self.evaluate([]))
        self.assertFalse(self.evaluate([status(description='PASS ' + 'b'*40)]))
        self.assertFalse(self.evaluate([status(state='failure')]))
        self.assertFalse(self.evaluate([status(creator={'login': 'stranger'})]))
        self.assertFalse(self.evaluate([status(), status(state='failure', id=2)]))
    def test_validate_states_and_latest_id(self):
        self.assertFalse(self.evaluate([status()], []))
        for state in ('queued', 'in_progress'):
            with self.subTest(state=state):
                self.assertFalse(self.evaluate([status()], [validate(status=state, conclusion=None)]))
        for conclusion in ('cancelled', 'timed_out', 'skipped', 'neutral', 'action_required', 'stale', 'failure', None):
            with self.subTest(conclusion=conclusion):
                self.assertFalse(self.evaluate([status()], [validate(conclusion=conclusion)]))
        self.assertFalse(self.evaluate([status()], [validate(head_sha='b' * 40)]))
        self.assertFalse(self.evaluate([status()], [validate(), validate(id=2, status='in_progress')]))
        self.assertTrue(self.evaluate([status()], [validate(id=1, conclusion='failure'), validate(id=2)]))
    def test_attest_rejects_old_head_before_post(self):
        args = SimpleNamespace(repo='owner/repo', sha=SHA, pr=7, verdict='pass', report_url_or_path='report.md')
        with patch.object(gate, 'api', return_value={'head': {'sha': 'b' * 40}}) as api:
            with self.assertRaises(RuntimeError):
                gate.attest(args)
            self.assertEqual(api.call_count, 1)

    def test_attest_reruns_latest_failed_run(self):
        args = SimpleNamespace(repo='owner/repo', sha=SHA, pr=7, verdict='pass', report_url_or_path='report.md')
        runs = [{'workflow_runs': [
            {'id': 10, 'name': 'Verify gate', 'head_sha': SHA, 'created_at': '2026-01-01', 'status': 'completed', 'pull_requests': [{'number': 7}]},
            {'id': 11, 'name': 'Verify gate', 'head_sha': SHA, 'created_at': '2026-01-02', 'status': 'completed', 'conclusion': 'failure', 'pull_requests': [{'number': 7}]},
        ]}]
        with patch.object(gate, 'api', side_effect=[{'head': {'sha': SHA}}, {}]) as api, \
             patch.object(gate, 'pages', return_value=runs), \
             patch.object(gate.subprocess, 'run', return_value=SimpleNamespace(returncode=0)) as rerun:
            self.assertTrue(gate.attest(args)[0])
            self.assertEqual(api.call_count, 2)
            rerun.assert_called_once_with(['gh', 'run', 'rerun', '11', '--repo', 'owner/repo'], capture_output=True, text=True)

        with patch.object(gate, 'api', side_effect=[{'head': {'sha': SHA}}, {}]), \
             patch.object(gate, 'pages', return_value=runs), \
             patch.object(gate.subprocess, 'run', return_value=SimpleNamespace(returncode=1)):
            with self.assertRaisesRegex(RuntimeError, 'status posted, but rerunning Verify gate failed'):
                gate.attest(args)

        with patch.object(gate, 'api', side_effect=[{'head': {'sha': SHA}}, {}]), \
             patch.object(gate, 'pages', return_value=[]):
            with self.assertRaisesRegex(RuntimeError, 'status posted, but no Verify gate run was found'):
                gate.attest(args)

    def test_find_gate_runs_by_head_and_merge_parent(self):
        merge = 'b' * 40
        runs = [{'workflow_runs': [
            {'id': 1, 'name': 'Verify gate', 'event': 'pull_request', 'head_sha': merge,
             'pull_requests': [], 'status': 'completed'},
            {'id': 2, 'name': 'Verify gate', 'event': 'workflow_run', 'head_sha': SHA,
             'pull_requests': [], 'status': 'completed'},
            {'id': 3, 'name': 'Verify gate', 'event': 'workflow_run', 'head_sha': merge,
             'workflow_run': {'head_sha': SHA}, 'status': 'completed'},
            {'id': 4, 'name': 'Verify gate', 'head_sha': SHA, 'status': 'in_progress'},
        ]}]
        with patch.object(gate, 'pages', return_value=runs), \
             patch.object(gate, 'api', return_value={'parents': [{'sha': 'c' * 40}, {'sha': SHA}]}) as api:
            self.assertEqual([r['id'] for r in gate.find_gate_runs('owner/repo', SHA, 7)], [1, 2, 3])
            api.assert_called_once_with('repos/owner/repo/commits/' + merge)
        with patch.object(gate, 'pages', return_value=runs), \
             patch.object(gate, 'api', return_value={'parents': [{'sha': 'c' * 40}, {'sha': 'd' * 40}]}):
            self.assertEqual([r['id'] for r in gate.find_gate_runs('owner/repo', SHA, 7)], [2, 3])

    def test_workflow_paths_permissions_and_no_checkout_on_rerun(self):
        from pathlib import Path
        import re
        text = Path(__file__).resolve().parents[1].joinpath('.github/workflows/verify-gate.yml').read_text()
        def block(job):
            start = text.index('\n  ' + job + ':\n') + 1
            m = re.search(r'\n  [a-z-]+:\n', text[start + len(job) + 2:])
            return text[start:] if m is None else text[start:start + len(job) + 2 + m.start() + 1]
        rerun = block('rerun-verify-gate')
        gate = block('verify-gate')
        self.assertIn("if: github.event_name == 'workflow_run'", rerun)
        self.assertNotIn('actions/checkout', rerun)
        self.assertIn('actions: write', rerun)
        self.assertIn('pull-requests: read', rerun)
        self.assertIn("if: github.event_name == 'pull_request'", gate)
        self.assertIn('actions/checkout', gate)
        self.assertNotIn('actions: write', gate)
        self.assertIn('contents: read', gate)
        self.assertIn('gh run rerun', rerun)
        self.assertNotIn('${{', rerun.split('run: |', 1)[1])

    def test_rerun_job_denies_contents_write(self):
        from pathlib import Path
        text = Path(__file__).resolve().parents[1].joinpath('.github/workflows/verify-gate.yml').read_text()
        def block(job):
            start = text.index('\n  ' + job + ':\n') + 1
            m = re.search(r'\n  [a-z-]+:\n', text[start + len(job) + 2:])
            return text[start:] if m is None else text[start:start + len(job) + 2 + m.start() + 1]
        rerun = block('rerun-verify-gate')
        self.assertNotIn('contents: write', rerun)
        self.assertNotIn('${{', rerun.split('run: |', 1)[1])

    def _rerun_script(self):
        text = Path(__file__).resolve().parents[1].joinpath('.github/workflows/verify-gate.yml').read_text()
        start = text.index('- name: Rerun pull request Verify gate for Validation head')
        m = re.search(r'^\s*run: \|\s*$', text[start:], flags=re.MULTILINE)
        assert m is not None
        block = text[start + m.end():]
        collected = []
        indent = None
        for line in block.splitlines():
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
        assert script.strip()
        return script + '\n'

    def _write_gh(self, tool_dir, scenario):
        # scenario: dict with prs_json (raw JSON for gh api), run_statuses
        # (list consumed in order), run_id. The shim emits realistic gh api
        # JSON; the real jq in the workflow script filters it.
        prs_json = scenario.get('prs_json', '[]')
        run_statuses = scenario.get('run_statuses', ['completed'])
        run_id = scenario.get('run_id', 42)
        # Embed the JSON via a heredoc-style file read: write it next to the
        # shim and cat it, so quoting cannot corrupt the payload.
        json_path = str(tool_dir / 'prs.json')
        Path(json_path).write_text(prs_json)
        script = "#!/bin/bash\n"
        script += "printf '%s\\n' \"$*\" >> \"$GH_LOG\"\n"
        script += 'case "$1 $2" in\n'
        script += '  "api --paginate")\n'
        script += f"    cat '{json_path}'\n"
        script += '    ;;\n'
        script += '  "run list")\n'
        script += '    call_file="$GH_CALLS"\n'
        script += '    count=$(cat "$call_file" 2>/dev/null || echo 0)\n'
        script += '    count=$((count + 1))\n'
        script += '    printf \'%s\' "$count" > "$call_file"\n'
        cases = []
        for idx, status in enumerate(run_statuses, start=1):
            cases.append(f'      {idx}) echo \'[{{"databaseId":{run_id},"status":"{status}"}}]\' ;;')
        script += '    case "$count" in\n'
        if cases:
            script += '\n'.join(cases) + '\n'
            script += '      *) echo \'[{"databaseId":' + str(run_id) + ',"status":"' + run_statuses[-1] + '"}]\' ;;\n'
        else:
            script += '      *) echo \'[]\' ;;\n'
        script += '    esac\n'
        script += '    ;;\n'
        script += '  "run rerun")\n'
        script += '    echo "rerun $*" >> "$GH_LOG"\n'
        script += '    ;;\n'
        script += '  *) echo "unknown gh args: $*" >&2; exit 99 ;;\n'
        script += 'esac\n'
        path = tool_dir / 'gh'
        path.write_text(script)
        path.chmod(0o755)
        sleep = tool_dir / 'sleep'
        sleep.write_text('#!/bin/bash\nexit 0\n')
        sleep.chmod(0o755)

    def _run_rerun(self, scenario, head_sha=None):
        script = self._rerun_script()
        with tempfile.TemporaryDirectory() as temp:
            tool_dir = Path(temp) / 'bin'
            tool_dir.mkdir()
            self._write_gh(tool_dir, scenario)
            env = os.environ.copy()
            env['PATH'] = str(tool_dir) + os.pathsep + env['PATH']
            env['GH_TOKEN'] = 'fixture-token-not-printed'
            env['GITHUB_REPOSITORY'] = 'owner/repo'
            env['HEAD_SHA'] = head_sha if head_sha is not None else SHA
            env['GH_LOG'] = str(Path(temp) / 'gh.log')
            env['GH_CALLS'] = str(Path(temp) / 'calls')
            Path(temp, 'gh.log').write_text('')
            result = subprocess.run(['bash', '-eo', 'pipefail', '-c', script],
                                    env=env, cwd=temp, capture_output=True, text=True)
            log = Path(temp, 'gh.log').read_text()
            return result, log

    def _pr_json(self, head_sha, merge_sha, state='open', number=7):
        import json as _json
        return _json.dumps([{
            'number': number,
            'state': state,
            'head': {'sha': head_sha},
            'merge_commit_sha': merge_sha,
        }])

    def _rerun_lines(self, log):
        return [line for line in log.splitlines() if line.startswith('rerun ')]

    def test_rerun_behaviour(self):
        # The workflow pipes gh api output through the real jq; skip if absent.
        import shutil as _shutil
        if _shutil.which('jq') is None:
            self.skipTest('jq is required to exercise the rerun PR lookup')
        head = 'a' * 40
        merge = 'b' * 40
        other = 'c' * 40
        open_payload = self._pr_json(head, merge)
        closed_payload = self._pr_json(head, merge, state='closed')
        other_payload = self._pr_json(other, 'd' * 40)

        # head SHA equals PR head: rerun, gh run rerun called with id 42.
        result, log = self._run_rerun(
            {'prs_json': open_payload, 'run_statuses': ['completed']}, head_sha=head)
        self.assertEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertEqual(self._rerun_lines(log), ['rerun run rerun 42 --repo owner/repo'])
        self.assertIn(f'--commit {head}', log)

        # SHA equals PR merge_commit_sha: rerun, and gh run list --commit
        # is called with the PR head sha, not the merge SHA.
        result, log = self._run_rerun(
            {'prs_json': open_payload, 'run_statuses': ['completed']}, head_sha=merge)
        self.assertEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertEqual(self._rerun_lines(log), ['rerun run rerun 42 --repo owner/repo'])
        self.assertIn(f'--commit {head}', log)
        self.assertNotIn(f'--commit {merge}', log)

        # SHA matches no open PR: exit 0, no rerun.
        result, log = self._run_rerun(
            {'prs_json': other_payload, 'run_statuses': ['completed']}, head_sha=head)
        self.assertEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertEqual(self._rerun_lines(log), [])

        # Closed PR only: exit 0, no rerun.
        result, log = self._run_rerun(
            {'prs_json': closed_payload, 'run_statuses': ['completed']}, head_sha=head)
        self.assertEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertEqual(self._rerun_lines(log), [])

        # in progress then completed: waits (sleep shim) then reruns
        result, log = self._run_rerun(
            {'prs_json': open_payload, 'run_statuses': ['in_progress', 'completed']}, head_sha=head)
        self.assertEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertEqual(self._rerun_lines(log), ['rerun run rerun 42 --repo owner/repo'])

        # never completes: non-zero, no rerun
        result, log = self._run_rerun(
            {'prs_json': open_payload, 'run_statuses': ['in_progress'] * 12}, head_sha=head)
        self.assertNotEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertEqual(self._rerun_lines(log), [])

        # no run found with an open PR: non-zero
        result, log = self._run_rerun(
            {'prs_json': open_payload, 'run_statuses': []}, head_sha=head)
        self.assertNotEqual(result.returncode, 0, (result.stdout, result.stderr))
        self.assertEqual(self._rerun_lines(log), [])

        # invalid HEAD_SHA refused before any gh call; also asserts the
        # whole-string check: a 40-hex line followed by a newline/second
        # line must not pass ([[ =~ ^...$ ]] requires the whole string).
        for bad in ('not-a-sha', 'a' * 40 + '\n' + 'b' * 40, 'A' * 40, 'a' * 39):
            with self.subTest(bad_repr=repr(bad)):
                result, log = self._run_rerun(
                    {'prs_json': open_payload, 'run_statuses': ['completed']}, head_sha=bad)
                self.assertEqual(result.returncode, 1, (result.stdout, result.stderr))
                self.assertEqual(log.strip(), '')

    def test_pagination_and_api_failure(self):
        with patch.object(gate, 'pages', side_effect=[[[status(context='other')], [status()]], [{'check_runs': [validate()]}]]):
            self.assertTrue(gate.gate('owner/repo', SHA)[0])
        with patch.object(gate, 'pages', side_effect=RuntimeError('GitHub API request failed')):
            with patch.object(sys, 'argv', ['verify_gate.py', '--repo', 'owner/repo', '--sha', SHA]), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(gate.main(), 1)

if __name__ == '__main__':
    unittest.main()
