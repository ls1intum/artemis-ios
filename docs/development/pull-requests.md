# Pull requests and CI

## Workflow

1. Branch from `develop`: `feature/<area>/<slug>`, `bugfix/<area>/<slug>` or `chore/<area>/<slug>` (for example `feature/exercises/text-parity`).
2. Make small, reviewable commits. Run the checks below.
3. Open a pull request against `develop`. Pull requests are squash-merged, so the title becomes the commit message.
4. Answer every review comment, push fixes, and re-check the pull request a few minutes after each push, because reviewers and review bots often add comments soon after.

## Rules

**PR-1 Title and commit format.** A title is `` `Area`: Imperative summary `` with the area in backticks, a capital letter after the colon, no trailing period, and at most about 70 characters. The summary says what the change does for the user or for the code, in the imperative mood (`Fix`, `Add`, `Remove`, `Update`). Commit messages on the branch follow the same format. Examples from the history:

- `` `Communication`: Fix text editor not clearing text after sending a message ``
- `` `Quiz`: Display code blocks in answer options ``
- `` `Development`: Parallelize build and test jobs ``

Use an existing area: `Communication`, `Development`, `Quiz`, `Notifications`, `General`, `Search`, `Lectures`, `Iris`, `Dashboard`, `FAQ`, `Exercises`, `CourseView`, `Calendar`, `Login`, `Navigation`. Add a new area only for a new feature area. GitHub appends the pull request number when it squash-merges.

**PR-2 One concern per pull request.** A pull request has one purpose and a diff that a reviewer can read in one sitting. Do not mix a feature with unrelated refactoring, formatting or dependency updates. Move preparatory refactoring into its own pull request or commit. Do not open a pull request with unfinished work. Use a draft instead.

**PR-3 Base branch and stacking.** Target `develop`. A pull request that depends on another open pull request targets that branch, says so at the top of its description, and merges the parent branch again whenever the parent changes. Resolve conflicts in the pull request branch by merging `origin/develop`. Do not rewrite history after a review has started, and do not force-push unless it cannot be avoided. Never merge `main` into a feature branch.

**PR-4 The description tells the truth.** A description contains:
- **What and why**, for a user or maintainer, in a few sentences.
- **How to test**, with concrete steps.
- **Validation**: exactly which commands you ran (tests, lint, build) and what they reported, and on which devices or simulators you checked the UI. Include screenshots or a short recording for visible changes. Remove personal data from them.
- **Known limitations and follow-ups**, including anything that you did not verify.

You MUST NOT claim a result that you did not observe, and MUST NOT leave numbers or statements from an earlier version of the change in the text. Update the description whenever the scope or the implementation changes.

**PR-5 Commits are clean.** Each commit builds. Commit messages explain the change and, where it is not obvious, the reason. Do not commit generated files, build output, local configuration, secrets or scratch files. Stage files by name, not with `git add -A`. Do not skip hooks or checks.

**PR-6 Run the CI gates locally before you push.** CI rejects a change that fails any of these, so run them first:
1. `scripts/lint.sh` reports no violation (strict SwiftLint with the version pinned in `Package.resolved`).
2. The full `ArtemisKitHostedTests` suite passes (`testing.md`).
3. The build and test logs contain no compiler or tool warning (`scripts/check-build-warnings.rb` checks them in CI).
4. The app scheme builds.

Do not push in the hope that CI will tell you. Every push restarts a run that takes a long time. Push once per round of work. If a check fails after your push, read the failing job's log, fix the cause, and run the checks again. A failure that clearly comes from the infrastructure (a job that never starts, a runner that disconnects) is reported, not worked around with code changes.

**PR-7 Version bump.** CI requires that `APP_VERSION_NUMBER` in `Artemis.xcodeproj/project.xcproj` differs from the version on `main` for pull requests that target `develop` (`check-version-bump.yml`). When `develop` and `main` have the same version, the first pull request that merges after a release bumps it, and the others are fine after they merge `develop`. Agree with the maintainers on who bumps it, and do not bump it in several pull requests at once, because the bumps conflict.

**PR-8 Handle every review comment.**
- Read the comment and the code around it, and check the claim against the code before you act.
- If the comment is right, change the code, add or adjust a test, and reply with the commit that fixes it.
- If you disagree or the comment is outdated, change nothing and reply with the reason.
- Resolve a thread only when the comment is fully addressed. If you answered with a proposal or deferred the work, leave it open for the reviewer.
- Also read the review bodies and the general conversation, not only the inline threads. A reviewer can leave blocking remarks there.
- Apply the point of a comment to the whole change, not only to the line that was marked. If a reviewer asks why you added a second way to do something, look for every other place where you did it.

**PR-9 Protect personal data and secrets.** Code, fixtures, logs, screenshots, recordings, descriptions and comments MUST NOT contain tokens, cookies, passwords, real names, e-mail addresses, student submissions or other personal data. Use clearly fake data. Do not add entitlements, permissions or background modes without approval. Report a suspected vulnerability privately to the maintainers instead of opening a public issue.

**PR-10 Dependencies and project files.** Dependency updates come from Renovate. Do not hand-edit `Package.resolved`, and do not edit `project.xcproj` for anything but the version bump and new files, targets or schemes that the change needs. The project file is in Xcode 27's own format: edit it in Xcode, or from a script with `scripts/set-project-setting.rb`, because the `xcodeproj` Ruby gem cannot read it. Keep `Package.swift` formatted and sorted like its neighbors. Adding or changing a dependency follows `ARCH-5`.

**PR-11 Definition of done.** A change is ready for review when all of these hold:
- [ ] It does one thing and the title follows `PR-1`.
- [ ] It follows the rules in this documentation, and every deviation is stated in the description with the rule ID.
- [ ] A test fails without the change, and the full suite, lint and the warnings gate pass locally.
- [ ] New UI handles loading, empty and failure states, works on iPhone and iPad, and was checked with VoiceOver, the largest text size and dark mode.
- [ ] No unused code, strings, assets, comments, `print` calls or unlinked `TODO`s remain.
- [ ] The description is complete and true (`PR-4`).

**PR-12 AI-assisted changes follow the same rules.** The author is accountable for every line, whether a person or a tool wrote it. An agent MUST run the checks of `PR-6` itself and report their real output. It MUST NOT claim that something passes without running it, invent APIs, files or test results, delete or weaken tests to get green, disable lint rules, or take destructive actions on the repository (force-push, hard reset, deleting branches) unless the user explicitly asks for it. When a rule is in the way, it asks the user.
