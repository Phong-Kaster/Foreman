# Foreman writes no comment in code unless the owner allows it for that file

On 2026-12-16 the owner ruled that Foreman writes code only: no comment, unless the owner gives permission.

Everything Foreman had learned until then pushed the other way. The owner's ruling of 2026-11-16 asked for a
KDoc ending in `@author` on every Kotlin declaration, and Foreman-Knowledge enforced it with the
`kdoc_author` check, so a Worker that wrote code without a comment failed its compile step
([ADR-052](./ADR-052-a-worker-is-dispatched-only-with-a-complete-brief-and-its-compile-step-runs-the-learned-checks.md))
and was sent back at hand-in ([ADR-055](./ADR-055-a-worker-does-not-hand-in-lines-that-break-a-learned-rule.md)).
Counted the same day with the new check, Kanso, Foreman-Proving-Ground and Photo-Edit-Toolbox hold about
53,600 comment lines in 1,778 Kotlin, Java, Gradle and XML files. Comments also cost attempts: several findings in
[ADR-053](./ADR-053-documentation-truth-is-checked-where-it-is-written-and-swept-once-at-the-verifier.md)
are KDocs that had stopped being true.

Foreman therefore writes no line comment, block comment, KDoc, Javadoc or XML comment, in production code, tests
and build scripts alike. A KDoc is a comment, so the ruling of 2026-11-16 now holds only in files the owner listed.

- **The instruction** is in the Worker's and the Reviewer's agent files and in `POLICIES.md`. It says outright that
  it wins over a Constraint, a recalled entry or a repository's `CLAUDE.md` that asks for a comment, because the
  repositories Foreman runs on still carry such lines, and a Constraint is otherwise binding.
- **The check** is `no_comment` in Foreman-Knowledge. It reads `.kt`, `.kts`, `.java`, `.gradle` and `.xml`, knows
  strings from code, and fails the Worker's compile step and hand-in on a comment in a line the Worker added. A
  comment whose text stood in a line the change removed is an old one, edited around or moved, and passes.
- **The permission** is a list of file globs per repository, `comments_allowed` in the owner's
  `~/.foreman/config.json`. `/foreman` copies it to `.harness/org/COMMENTS_ALLOWED` at launch, as it does the
  scopes ([ADR-058](./ADR-058-an-organisation-entry-may-name-the-kinds-of-app-it-holds-in.md)). The engine is
  already denied writing that folder, so it cannot give itself permission. `/foreman` adds globs only when the person asks for comments and names
  the files.

**Confirmed by the owner the same day:** no comment is Foreman's default, and the rule for writing comments (a KDoc
ending in `@author`) applies only where the owner specifically asks for them.

Comments already in a repository stay. One that a change makes untrue is deleted, never rewritten.

## Considered Options

- **The instruction alone.** Rejected: the trailing-lambda rule was in the Brief and was still broken until a
  script checked it. A rule enforced by a script is a rule (ADR-002).
- **Keep KDoc and forbid only other comments.** Rejected: the owner said code only, twice, without an exception.
  This was the closest call, because it reverses a rule one month old.
- **A sentence in the PRD as the permission.** Rejected: a script cannot read it, so the check would refuse what
  the owner had just allowed.
- **A marker comment in the file as the permission.** Rejected: the engine writes the file, so it could allow itself.
- **Remove the comments already there.** Rejected: nobody asked for it, and it would bury each task's diff.
- **Delete the name `kdoc_author`.** Rejected: Foreman-Proving-Ground's Knowledge has an entry that names it, and an
  unknown check makes the whole store unreadable. The name stays and reports nothing.

## Consequences

- **What would change this:** the owner asking for comments again, or a repository whose public API must carry
  documentation; the second is what `comments_allowed` is for.
- Foreman's own scripts keep the comments they have, and so do the repositories it runs on.
- **Decided by the owner, 2026-12-16:** the rule changes Foreman only; no consumer repository's code or Knowledge is
  edited for it. Foreman-Proving-Ground's lesson `kdoc-author-tag-on-every-function` and Photo-Edit-Toolbox's
  Constraint and topic `compile-check-rules` still ask for KDoc, and Workers and the Reviewer are told this rule wins.
  **What would change it:** a run in which a Worker keeps following such an entry anyway.
- **Open:** a repository whose own test demands KDoc contradicts the rule. Kanso's `KdocCoverageTest` does: a new
  class there fails either the test or the check unless the owner lists those files in `comments_allowed`.
- **Open:** other languages, and any run without Foreman-Knowledge, have the instruction and the Reviewer, no check.
- **Not solved:** not yet seen in a real run. The check is tested and was read against the three repositories' code;
  a Foreman run on the Proving Ground has still to show a Worker following it.
