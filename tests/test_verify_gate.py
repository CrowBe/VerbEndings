"""Offline tests for the verification status gate."""
import unittest
import contextlib
import io
import sys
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

    def test_pagination_and_api_failure(self):
        with patch.object(gate, 'pages', side_effect=[[[status(context='other')], [status()]], [{'check_runs': [validate()]}]]):
            self.assertTrue(gate.gate('owner/repo', SHA)[0])
        with patch.object(gate, 'pages', side_effect=RuntimeError('GitHub API request failed')):
            with patch.object(sys, 'argv', ['verify_gate.py', '--repo', 'owner/repo', '--sha', SHA]), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(gate.main(), 1)

if __name__ == '__main__':
    unittest.main()
