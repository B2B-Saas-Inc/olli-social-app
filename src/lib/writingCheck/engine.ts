import { LocalLinter, SuggestionKind, type BinaryModule } from 'harper.js'
import { ruleSettings, skippedRanges, SOCIAL_WORDS, toIssues, type Finding, type Issue } from './rules.ts'

export type CheckResult = { english: boolean; issues: Issue[] }

// Harper's own language guess rejects English posts with emoji or one misspelling.
// Its dictionary tells better: it knows most words of an English post.
const MIN_WORDS_TO_JUDGE_LANGUAGE = 6
const MAX_UNKNOWN_SHARE = 0.4
const UNKNOWN_WORD_RULES = ['SpellCheck', 'SplitWords']

function isEnglish(text: string, findings: Finding[]): boolean {
  const skipped = skippedRanges(text)
  const isProse = (at: number) => !skipped.some((range) => at >= range.start && at < range.end)
  const words = [...text.matchAll(/\p{L}[\p{L}'’]*/gu)].filter((word) => isProse(word.index)).length
  const unknown = findings.filter((f) => UNKNOWN_WORD_RULES.includes(f.rule) && isProse(f.start)).length
  return words < MIN_WORDS_TO_JUDGE_LANGUAGE || unknown / words <= MAX_UNKNOWN_SHARE
}

/** Checks text with Harper. Blocks while it works, so the app runs it in a worker. */
export function createEngine(binary: BinaryModule, dialect: number) {
  const linter = new LocalLinter({ binary, dialect })
  let words = ''
  const ready = (async () => {
    await linter.setLintConfig(ruleSettings(await linter.getLintDescriptions()))
    await linter.importWords(SOCIAL_WORDS)
  })()

  return async function check(text: string, dictionary: string[]): Promise<CheckResult> {
    await ready
    const key = dictionary.join('\n')
    if (key !== words) {
      await linter.clearWords()
      await linter.importWords([...SOCIAL_WORDS, ...dictionary])
      words = key
    }
    const findings: Finding[] = []
    for (const [rule, lints] of Object.entries(await linter.organizedLints(text, { language: 'plaintext' }))) {
      for (const lint of lints) {
        const { start, end } = lint.span()
        const fixes = lint.suggestions().map((s) =>
          s.kind() === SuggestionKind.InsertAfter ? text.slice(start, end) + s.get_replacement_text() : s.get_replacement_text())
        findings.push({ rule, kind: lint.lint_kind(), start, end, message: lint.message(), fixes })
        lint.free()
      }
    }
    return isEnglish(text, findings) ? { english: true, issues: toIssues(text, findings) } : { english: false, issues: [] }
  }
}
