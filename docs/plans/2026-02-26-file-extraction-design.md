# File Extraction Design

**Date:** 2026-02-26
**Goal:** Extract Rails source files from text dump files into the project directory.

## Context

The Rails app source was delivered as 6 `.txt` files, each containing multiple embedded source files in the format:

```
=== FILE: path/to/file.rb ===
[file contents]
=== END FILE ===
```

## Approach

Write a Ruby extraction script (`extract.rb`) that:

1. Globs all `.txt` files in the project root
2. Parses `=== FILE: <path> ===` ... `=== END FILE ===` blocks
3. `mkdir_p` each directory and writes file content verbatim
4. Prints each created path and a summary
5. Warns on any `.txt` file that yields 0 extracted files

## Files to extract from

- `olli-api-controllers.txt`
- `olli-api-jobs-and-readme.txt`
- `ollie-api-gemfile-and-config.txt`
- `ollie-api-migrations.txt`
- `ollie-api-models.txt` (suspicious — may be empty)
- `ollie-api-services-policies-serializers.txt`

## Output location

Extracted in-place into `/Users/ejwhite/Documents/coding/olli-v2/` using relative paths from the embedded file headers.

## Post-extraction

The `.txt` source dumps and `extract.rb` can be deleted once extraction is verified.
