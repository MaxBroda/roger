# 0011. Dictionary as biasing plus correction, with warnings instead of a veto

Status: Accepted

## Context

Roger is used for German dictation full of English product names and technical terms. A German-listening model breaks these up in predictable ways: `Claude` arrives as `Cloud` or `klaut`, abbreviations arrive as syllables (`ah pi ei` for `API`), multi-word names arrive split or glued together. Some terms are heard correctly but written in the wrong case.

Two tools exist. The recognizer accepts a list of expected words (`ContextBiasing`, see 0001), but that is only a nudge, and a long list makes these models invent words on unclear audio. A text replacement after recognition is deterministic, but it rewrites text nobody compares against the original again: a bad rule does silent damage everywhere its pattern appears.

## Decision

### Two kinds of entry, two halves

A `DictionaryEntry` is one record of two kinds:

- A term stores only `written`. It fixes the spelling (`Pull Requests`) and feeds biasing.
- A correction stores `heard` and `written`: hears X, writes Y.

The dictionary acts twice. Before recognition, `PhraseDictionary.biasPhrases(limit:)` sends at most 60 phrases to the recognizer. Words with a recorded mishearing go first, because they are proven misses and the correction pass only catches forms someone already wrote down; among them the most recently corrected lead, since that is the word currently being fought. Multi-word phrases come next, because they are harder to hit and gain the most. After recognition, `DictionaryCorrector` applies the rules. Biasing nudges; correction binds.

A correction yields two rules: the misheard form, and the target's own spelling. The second is free and covers a name heard correctly but written in lowercase. A pair that differs only in case and separators (`pull requests` to `Pull Requests`) is rejected, because the term rule already covers it. A pair with a different word count (`ray cast` to `Raycast`) stays, because a single-word term never finds the split form.

Patterns are unique per kind, compared without case and separators. Adding an entry with an existing pattern replaces it, so two contradicting rules never sit side by side with sort order deciding.

### How rules match

- Between the words of a pattern the rule allows nothing, whitespace or a hyphen. Allowing nothing is deliberate: language models like to glue multi-word names together, so `CloudCode` and `Cloud-Code` must match `cloud code`.
- A rule only fires on the complete pattern at word boundaries on both sides, so `Commit` does not fire inside `Commits` and `cloud code` does not fire inside `Cloudflare`. The right boundary is part of the rule's regular expression; the left one is checked in the correction pass before a rule is tried.
- `TextCorrector` makes one left-to-right pass. At each word start it takes the first matching rule. Rules are sorted by specificity (word count first, then length), so the sort is the "longest match wins" rule: `Claude Code` wins where `Code` would also match. At equal specificity a misheard-form rule comes before a spelling rule, because it changes something. Hits never overlap, and written output is never matched again.
- Every change is reported as an `AppliedCorrection` and stored with the history record. A text that is right otherwise looks exactly like one that was never wrong.

### Risk check: warn, do not veto

`DictionaryEntry.risks` inspects the pattern (the heard form for a correction, the written form for a term):

- A single word on the common-word list: the rule fires everywhere that word appears.
- A single-word correction shorter than four characters: short patterns hit unintended text. Terms are exempt, because a term only spells itself; otherwise every abbreviation would carry a warning.
- A multi-word pattern whose words, glued together, form a common word. Since the separator may be empty, the rule hits that word too.

The window shows these as warnings while editing and as a marker on the entry. Saving is never blocked. Only the owner knows whether `cloud` is an ordinary word for them or always a misheard `Claude`.

The common-word list holds German function and everyday words and English everyday words that collide with product names. It deliberately holds no domain terms: `Commit` or `Merge` are exactly the words that belong capitalised, and warning about them would devalue every other warning.

### Seed

A new or reset dictionary starts from `DictionarySeed`, aimed at German dictation about software development: tools, languages, frameworks, Git and workflow words, UI words said in English inside a German sentence, and fixed English phrases. The misheard forms follow how a German-listening model breaks up English names. The seed contains `cloud` to `Claude` despite the common-word warning: it is by far the most frequent mix-up, and rewriting the ordinary word is the accepted cost. A test keeps the seed free of rejected pairs and duplicate patterns.

## Alternatives

### Biasing only

No rewriting, no risk of damage. The recognizer treats the list as a hint and still misses; the dictionary would have no binding effect.

### Correction only

Deterministic, but it only catches forms someone already wrote down, and recognition never gets the chance to hear the term right.

### Hard veto on risky entries

Refuse entries that match a common word or are too short. Safer for a careless user, but it forbids exactly the entries that fix the most frequent mishearings. The check cannot know the user's vocabulary.

### Substring or token-based replacement

Simpler matching. Substring replacement fires inside longer words; token-based matching misses glued and hyphenated forms of multi-word names.

## Consequences

- A rule can be read and predicted from its entry: complete pattern, word boundaries, longest wins.
- A risky entry stays the user's decision, and the warning text says what it will do.
- The common-word list must stay free of domain terms, or warnings lose their meaning.
- Rules carry compiled regular expressions, so the store keeps them and rebuilds them only when the dictionary changes. Every change, including an edit to the file, also pushes a new bias list to the recognizer.
- The bias list is capped. New entries beyond the cap still correct, but no longer bias.
