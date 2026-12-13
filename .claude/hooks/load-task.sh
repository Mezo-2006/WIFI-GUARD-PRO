#!/usr/bin/env bash
# Claude Code SessionStart hook: whatever this prints is added to Claude's context.
root="${CLAUDE_PROJECT_DIR:-.}"
branch=$(git -C "$root" branch --show-current 2>/dev/null)
case "$branch" in
    member1-*) dir=01-connectivity ;;
    member2-*) dir=02-netinfo ;;
    member3-*) dir=03-usage ;;
    member4-*) dir=04-interface ;;
    member5-*) dir=05-reporting ;;
    *) echo "Branch '$branch' is not a member branch. Ask which member you are helping, then read modules/<folder>/TASK.md."
       exit 0 ;;
esac
echo "Current branch: $branch. Follow this task file, including its File → agent table."
cat "$root/modules/$dir/TASK.md" "$root/modules/$dir/README.md"
