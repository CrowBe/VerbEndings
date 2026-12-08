#!/usr/bin/env python3
"""Evaluate or post a SHA-bound verification status using GitHub CLI."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

CONTEXT = 'verify/verbendings'
SHA = re.compile(r'^[0-9a-f]{40}$')

def api(endpoint, *options):
    result = subprocess.run(['gh', 'api', *options, endpoint], capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError('GitHub API request failed')
    try:
        return json.loads(result.stdout)
    except ValueError as exc:
        raise RuntimeError('invalid GitHub API response') from exc

def pages(endpoint):
    result = api(endpoint, '--paginate', '--slurp')
    if not isinstance(result, list):
        raise RuntimeError('invalid paginated response')
    return result

def evaluate(sha, statuses, checks, posters):
    if not SHA.fullmatch(sha):
        return False, 'invalid SHA'
    matching = [s for s in statuses if s.get('context') == CONTEXT]
    if not matching:
        return False, 'missing verify status'
    latest = max(matching, key=lambda s: (s.get('created_at', ''), s.get('id', 0)))
    if latest.get('state') != 'success':
        return False, 'latest verify status is ' + str(latest.get('state'))
    if not re.match(r'^PASS ' + re.escape(sha) + r'(?:\s|$)', latest.get('description') or ''):
        return False, 'verify status description does not match SHA'
    if (latest.get('creator') or {}).get('login') not in posters:
        return False, 'verify status poster is not authorised'
    validation = [c for c in checks if c.get('name') == 'validate' and c.get('head_sha') == sha]
    if not validation:
        return False, 'validate check absent'
    latest_check = max(validation, key=lambda c: c.get('id', 0))
    detail = latest_check.get('conclusion') if latest_check.get('status') == 'completed' else latest_check.get('status')
    if latest_check.get('status') == 'completed' and detail == 'success':
        return True, 'verify status accepted; validate check: success'
    return False, 'validate check: ' + str(detail)

def gate(repo, sha):
    statuses = [item for page in pages(f'repos/{repo}/commits/{sha}/statuses?per_page=100') for item in page]
    checks = [item for page in pages(f'repos/{repo}/commits/{sha}/check-runs?per_page=100') for item in page['check_runs']]
    posters = {line.strip() for line in Path(__file__).with_name('verify_gate_posters.txt').read_text().splitlines() if line.strip() and not line.lstrip().startswith('#')}
    return evaluate(sha, statuses, checks, posters)

def find_gate_runs(repo, sha, pr_number):
    runs = [run for page in pages(f'repos/{repo}/actions/workflows/verify-gate.yml/runs?per_page=100')
            for run in page['workflow_runs']]
    matches = []
    unresolved = False
    for run in runs:
        if run.get('name') != 'Verify gate' or run.get('status') != 'completed':
            continue
        associated = run.get('pull_requests') or []
        if (run.get('head_sha') == sha or (run.get('workflow_run') or {}).get('head_sha') == sha
                or any((pr.get('head') or {}).get('sha') == sha for pr in associated)):
            matches.append(run)
            continue
        # Pull request runs can name the synthetic merge commit rather than the head.
        # Its second parent identifies the exact head even when pull_requests is empty.
        merge_sha = run.get('head_sha')
        if run.get('event') != 'pull_request' or not SHA.fullmatch(merge_sha or ''):
            continue
        if pr_number is not None and associated and not any(pr.get('number') == pr_number for pr in associated):
            continue
        try:
            commit = api(f'repos/{repo}/commits/{merge_sha}')
        except RuntimeError:
            unresolved = True
            continue
        parents = commit.get('parents') or []
        if len(parents) >= 2 and parents[1].get('sha') == sha:
            matches.append(run)
    if not matches and unresolved:
        raise RuntimeError('status posted, but some Verify gate runs could not be resolved')
    return matches

def attest(args):
    if not SHA.fullmatch(args.sha):
        raise RuntimeError('invalid SHA')
    if args.pr is not None:
        pr = api(f'repos/{args.repo}/pulls/{args.pr}')
        if pr['head']['sha'] != args.sha:
            raise RuntimeError('SHA is not the current pull request head')
    state = 'success' if args.verdict == 'pass' else 'failure'
    description = ('PASS ' if state == 'success' else 'BLOCKED ') + args.sha
    options = ['-X', 'POST', '-f', 'state=' + state, '-f', 'context=' + CONTEXT, '-f', 'description=' + description]
    if args.report_url_or_path.startswith(('https://', 'http://')):
        options += ['-f', 'target_url=' + args.report_url_or_path]
    api(f'repos/{args.repo}/statuses/{args.sha}', *options)
    runs = find_gate_runs(args.repo, args.sha, args.pr)
    if not runs:
        raise RuntimeError('status posted, but no Verify gate run was found to rerun')
    latest = max(runs, key=lambda r: (r.get('created_at', ''), r['id']))
    rerun = subprocess.run(['gh', 'run', 'rerun', str(latest['id']), '--repo', args.repo], capture_output=True, text=True)
    if rerun.returncode:
        raise RuntimeError('status posted, but rerunning Verify gate failed')
    return True, 'status posted and Verify gate rerun requested'

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', nargs='?', choices=['attest'])
    parser.add_argument('--repo', required=True)
    parser.add_argument('--sha', required=True)
    parser.add_argument('--verdict', choices=['pass', 'blocked'])
    parser.add_argument('--report-url-or-path')
    parser.add_argument('--pr', type=int)
    args = parser.parse_args()
    try:
        if args.action:
            if not args.verdict or not args.report_url_or_path:
                raise RuntimeError('attest requires --verdict and --report-url-or-path')
            ok, reason = attest(args)
        else:
            ok, reason = gate(args.repo, args.sha)
    except (RuntimeError, OSError, KeyError, TypeError, ValueError, AttributeError) as exc:
        ok, reason = False, str(exc)
    print(('PASS: ' if ok else 'FAIL: ') + reason.replace('\n', ' '))
    return 0 if ok else 1

if __name__ == '__main__':
    sys.exit(main())
