# Paper logbook scan

Free. The diver photographs logbook pages, checks each dive against its page,
and adds the ones that are right. Everything happens on the phone, offline.

## Steps

1. **Pages.** Apple's document camera (VisionKit), or photos already taken.
2. **Text.** Apple's text recognition (Vision), printed and handwritten:
   `App/VisionPageReader.swift`. It returns pieces of text with positions.
3. **Dives.** `PelagicKit/Import/PaperLog` turns text into draft dives. No Apple
   API here: Android and the web can follow the same rules and tests.
4. **Check.** Each draft opens under its page. Values the reader wasn't sure of
   say why. Only checked dives are saved.

The page photos stay in memory while they are checked. They are never saved,
synced or sent anywhere.

## Page layouts it understands

- Printed forms with the value beside, under or above its label.
- Several forms on a page, stacked or side by side.
- Tables with one dive per row.
- Plain handwriting with units ("18m 45 min 200-50 bar"), one dive per date.

## Decisions (Claude's, change any of them)

- **Units:** a written unit wins, then the one printed on the form, then the one
  used elsewhere in the scan, then what the number can only be (3000 is psi),
  then the diver's own setting, marked "No unit on the page".
- **03/04/2019:** settled by another date in the same scan (25/04), or by a
  printed DD/MM, else by the diver's date setting, marked.
- **No time:** noon, marked. An hour later for the next dive that day.
- **No date:** the dive can't be added until the diver sets one.
- **Dive numbers:** like every import, dives are numbered by date. The number on
  the paper is kept on the import record.
- **Misread site names:** iOS 27 reads a handwritten "Reef" as "Reet". One wrong
  letter is put right when the word is a common one in site names (reef, wall,
  arch...) or the diver has logged that site before, and marked "Spelling
  corrected". Rules: `PaperLogNames`.
- **Already logged:** the same day with a similar time, or depth and dive time,
  is pointed out, not skipped, because paper is often vague.

## Limits

- Labels are matched in English only. The word lists are in
  `PaperLogLabel.phrases`.
- Ticked boxes, circled words and depth-profile drawings aren't read. The text
  printed next to them may show up under "Also on the page".
- Tested on typed-out pages and drawn sample pages, not yet on photos of a real
  logbook.
