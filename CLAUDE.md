# WiFi Guard Pro: instructions for Claude

AASTMT Operating Systems project (Idea 1). Five members, one task each, one branch each.
Pure Bash on Ubuntu. No Python, Docker, database or web dashboard.

## The assignment
The course spec is imported here. We are doing **Idea 1 only** (ignore Idea 2). Check every change against it,
and keep the required features working when adding advanced ones.

@OS-Project.md

## Do this first, every session, before any other work
1. Run `git branch --show-current`.
2. Find your row below and **read that folder's `TASK.md` and `README.md` completely**. Read them again
   after switching branch or if they are no longer in context.
3. If the branch is not in the table, ask which member you are helping.

| Branch | Member | Folder |
|---|---|---|
| `member1-connectivity` | 1: Internet connection | `modules/01-connectivity/` |
| `member2-netinfo` | 2: Network information | `modules/02-netinfo/` |
| `member3-usage` | 3: Usage monitoring | `modules/03-usage/` |
| `member4-interface` | 4: Interface | `modules/04-interface/` |
| `member5-reporting` | 5: Reporting and documentation | `modules/05-reporting/`, `docs/`, `tests/` |

## Always pick the best agent for the file
Before editing a file, look it up in the "File → agent" table of your `TASK.md` and delegate the work to
that subagent (from `.claude/agents/`). Say which agent you picked. For a file that is not listed, choose
the agent whose description fits best.

- Before every commit: **Code Reviewer** reviews the diff.
- Bug fixes: **Minimal Change Engineer**.
- Branches, rebases, conflicts, pull requests: **Git Workflow Master**.

These rules override any agent's own habits: keep it pure Bash and add no new frameworks.

## Project rules
- Edit only your own folder and your own `tests/test_*.sh`. `lib/`, `config/` and `wifiguard.sh` are
  shared: ask the member before touching them.
- Modules define functions and run only under `wgp_is_main` (so they can be sourced).
- `*_kv` prints `key=value`, `*_show` prints for humans, parsers are pure and tested with fixtures.
- A missing optional tool prints a hint; it never crashes.
- LF line endings only.
- New feature scripts register in the CLI and menu with one header line:
  `# WGP-FEATURE: --flag | Menu title`. Do not edit the menu or router for this.

## Check before committing
```bash
bash tests/run_tests.sh
find . -name '*.sh' -print0 | xargs -0 shellcheck -x -S warning
```
Commit style: `feat(member3): ...`, `fix(member1): ...`. Push only your own branch, then open a
pull request into `main`.

## The member must understand the code
Each member explains their part to the TA, and the project is graded on that discussion. After a change,
explain what it does in simple words and name the Linux commands and OS concepts it uses.
