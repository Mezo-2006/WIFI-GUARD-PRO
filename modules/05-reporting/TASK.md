# Task: Member 5, Reporting and Documentation (`member5-reporting`)

## Required by the spec
- [ ] Save results in TXT files with date and time
- [ ] Generate simple network reports
- [ ] Test the complete system
- [ ] Project documentation and installation instructions

## Advanced feature on this branch: health digest (`digest.sh`)
Summarises the last N days (availability, latency, quality, outages) and saves it as a TXT file.

## File → agent
| File | Agent |
|---|---|
| `report.sh`, `digest.sh`, `logger.sh`, `scheduler.sh` | SRE (Site Reliability Engineer) |
| `history.sh` (trend graphs) | Data Visualization Engineer |
| `tests/*.sh` | Test Automation Engineer |
| `docs/*.md`, `README.md` | Technical Writer |
| Final check of the whole system | Reality Checker |

## Next steps
- [ ] Merge the other four pull requests one by one and run the tests after each
- [ ] Document the four other new features in `docs/USER_GUIDE.md`
- [ ] Fill in names and IDs in `docs/TEAM.md`
