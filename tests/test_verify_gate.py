"""Offline tests for the verification status gate."""
import unittest
import contextlib
import io
import sys
from types import SimpleNamespace
from unittest.mock import patch
from tools.checks import verify_gate as gate

SHA = 'a' * 40

def status(**changes):
    result = {'context': gate.CONTEXT, 'state': 'success', 'description': 'PASS ' + SHA,
              'creator': {'login': 'CrowBe'}, 'created_at': '2026-01-01T00:00:00Z', 'id': 1}
    result.update(changes)
    return result

class GateTests(unittest.TestCase):
    def evaluate(self, statuses, checks=()):
        return gate.evaluate(SHA, statuses, checks, {'CrowBe'})[0]
    def test_statuses(self):
        self.assertTrue(self.evaluate([status()]))
        self.assertFalse(self.evaluate([]))
        self.assertFalse(self.evaluate([status(description='PASS ' + 'b'*40)]))
        self.assertFalse(self.evaluate([status(state='failure')]))
        self.assertFalse(self.evaluate([status(creator={'login': 'stranger'})]))
        self.assertFalse(self.evaluate([status(), status(state='failure', id=2)]))
        self.assertFalse(self.evaluate([status()], [{'name': 'validate', 'head_sha': SHA, 'status': 'completed', 'conclusion': 'failure'}]))
        self.assertTrue(self.evaluate([status()], [{'id': 1, 'name': 'validate', 'head_sha': SHA, 'status': 'completed', 'conclusion': 'failure'}, {'id': 2, 'name': 'validate', 'head_sha': SHA, 'status': 'in_progress'}]))
    def test_attest_rejects_old_head_before_post(self):
        args = SimpleNamespace(repo='owner/repo', sha=SHA, pr=7, verdict='pass', report_url_or_path='report.md')
        with patch.object(gate, 'api', return_value={'head': {'sha': 'b' * 40}}) as api:
            with self.assertRaises(RuntimeError):
                gate.attest(args)
            self.assertEqual(api.call_count, 1)

    def test_pagination_and_api_failure(self):
        with patch.object(gate, 'pages', side_effect=[[[status(context='other')], [status()]], [{'check_runs': []}]]):
            self.assertTrue(gate.gate('owner/repo', SHA)[0])
        with patch.object(gate, 'pages', side_effect=RuntimeError('GitHub API request failed')):
            with patch.object(sys, 'argv', ['verify_gate.py', '--repo', 'owner/repo', '--sha', SHA]), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(gate.main(), 1)

if __name__ == '__main__':
    unittest.main()
