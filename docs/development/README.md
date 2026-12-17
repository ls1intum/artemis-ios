# Developer guidelines

These guidelines keep the Artemis iOS codebase consistent, modern and maintainable.
They apply to every change, whether written by a person or by an AI agent. The author of a change is responsible for it.

| Document | Rule prefix | Covers |
| --- | --- | --- |
| [Architecture](architecture.md) | `ARCH` | Modules, dependencies, layering, core modules, platform targets |
| [Networking and services](networking-and-services.md) | `NET` | `APIClient`, the generated OpenAPI client, the service pattern, models, errors |
| [Swift style](swift-style.md) | `SWIFT` | Observation, concurrency, naming, access control, errors, SwiftLint, dead code |
| [SwiftUI and design](ui-and-design.md) | `UI` | SwiftUI first, design library, markdown, web content, accessibility, adaptive layout |
| [Localization](localization.md) | `L10N` | String Catalogs, generated symbols, formatting |
| [Testing](testing.md) | `TEST` | XCTest, fixtures, determinism, running the suite |
| [Pull requests and CI](pull-requests.md) | `PR` | Commits, PR titles and descriptions, CI gates, review handling, definition of done |

`AGENTS.md` in the repository root is a one-page summary of this documentation.

## How to read the rules

- **MUST** and **MUST NOT** are requirements. A change that breaks one is not ready to merge.
- **SHOULD** and **SHOULD NOT** are the default. Deviate only with a reason that you state in the pull request.
- Every rule has an ID such as `NET-1`. Cite the ID in review comments and in the pull request when you deviate.
- The rules apply to **new and changed code**. Existing code that does not follow a rule (it is marked as *Legacy* where we know of it) is not a precedent. When you touch such code substantially, bring it in line in the same change or in a separate preparatory commit.
- When this documentation and the code disagree, the documentation describes the target. Fix the code, or change the documentation in a pull request of its own that explains why.

## Changing these guidelines

Guidelines change through a normal pull request with the title prefix `` `Development` ``.
A rule must be specific, checkable in review, and justified by a reason that is written down.
Do not add a rule that the build or SwiftLint already enforces. Link to the configuration instead.
Keep [`AGENTS.md`](../../AGENTS.md) in step with any rule that you add, remove or reword.

## Review checklist

Reviewers and authors can use this list before approving or requesting review.

1. Is every network call going through `APIClient` inside a service (`NET-1`, `NET-2`)?
2. Does the change reuse an existing component instead of adding a parallel one (`ARCH-3`, `UI-3`, `UI-4`)?
3. Are all user-visible strings keys of the module's `Resources/Localizable.xcstrings`, read through their generated symbols (`L10N-1`, `L10N-2`)?
4. Is the new UI SwiftUI with `@Observable` state and async/await (`SWIFT-1`, `SWIFT-2`, `UI-1`)?
5. Does every new screen handle loading, empty and failure states, and is it accessible with large text and VoiceOver (`UI-8`, `UI-9`)?
6. Does a test fail without the change, and does the full suite pass (`TEST-1` to `TEST-4`)?
7. Are lint and the build free of warnings (`SWIFT-3`, `PR-6`)?
8. Does the title follow the convention and does the description tell the truth (`PR-1`, `PR-4`)?
9. Is there anything left that is unused, commented out, duplicated or unexplained (`SWIFT-10`)?
