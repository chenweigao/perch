#!/usr/bin/env python3
"""Run a built check binary and say plainly whether it passed, failed, or never ran.

A host that kills a freshly built binary leaves an exit status that reads like a failed
assertion, and a check that never reached a verdict is easy to record as a pass. This
wrapper separates the three outcomes and exits with a code that says which one happened:

- 0  the check ran and passed
- 1  the check ran and failed: a non-zero exit, a trapped precondition, or a receipt
     that does not say `passed`
- 3  the check never reached a verdict: the host killed it (SIGKILL/SIGTERM), it could
     not start, or it timed out

Nothing here interprets the check's own output; the child writes straight to this
process's stdout and stderr.
"""
import argparse
import json
import signal
import subprocess
import sys
from pathlib import Path

# A host that kills the process leaves no verdict at all; every other signal is the
# check itself stopping (a trapped Swift precondition, a crash) and is a real failure.
HOST_KILL_SIGNALS = {signal.SIGKILL, signal.SIGTERM}


def signal_name(number):
    try:
        return signal.Signals(number).name
    except ValueError:
        return f"signal {number}"


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--label", required=True, help="what the check is called, used in the verdict line")
    parser.add_argument("--receipt", help="JSON file the check writes; it must report status \"passed\"")
    parser.add_argument("--timeout", type=float, default=60.0, help="seconds before the run counts as never finished")
    parser.add_argument("command", nargs=argparse.REMAINDER, help="the check command, after --")
    args = parser.parse_args()
    command = args.command[1:] if args.command[:1] == ["--"] else args.command
    if not command:
        parser.error("a command is required after --")

    try:
        completed = subprocess.run(command, timeout=args.timeout)
    except FileNotFoundError as error:
        print(f"NOT VERIFIED: {args.label} could not start ({error}); it did not run and must not be counted as passing.")
        return 3
    except subprocess.TimeoutExpired:
        print(f"NOT VERIFIED: {args.label} did not finish within {args.timeout:g}s; "
              "it reached no verdict and must not be counted as passing.")
        return 3

    code = completed.returncode
    if code < 0 or code in (128 + int(signal.SIGKILL), 128 + int(signal.SIGTERM)):
        number = -code if code < 0 else code - 128
        name = signal_name(number)
        if number in {int(value) for value in HOST_KILL_SIGNALS}:
            print(f"NOT VERIFIED: {args.label} was killed by {name} (exit {128 + number}) before it reached a verdict; "
                  "it did not run and must not be counted as passing.")
            return 3
        print(f"FAIL: {args.label} was stopped by {name} (a failed precondition or a crash).")
        return 1
    if code != 0:
        print(f"FAIL: {args.label} exited with status {code}.")
        return 1
    if args.receipt:
        path = Path(args.receipt)
        try:
            result = json.loads(path.read_text())
        except (OSError, ValueError) as error:
            print(f"FAIL: {args.label} exited 0 but wrote no readable receipt at {path} ({error}).")
            return 1
        if not isinstance(result, dict) or result.get("status") != "passed":
            print(f"FAIL: {args.label} exited 0 but its receipt does not report a pass: {result!r}.")
            return 1
    print(f"PASS: {args.label}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
