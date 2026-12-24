## What this changes

<!-- What does it do, and why? Link an issue if there is one. -->

## How it was tested

<!-- Tests added or run, and what you checked by hand in the app. -->

## Checklist

- [ ] Originals are still never written to, and saves never overwrite a file
- [ ] The preview still matches the saved file
- [ ] Any new on-screen text is plain and short
- [ ] Tests added or updated; `ctest -R simple` passes
- [ ] Anything new that can be tapped has an `Accessible.name`, and `scripts/bugs/windows-check/check.ps1` checks the new feature
- [ ] C++ formatted with `clang-format-14`
- [ ] `CHANGELOG.md` updated under **Unreleased** for anything a user would notice
