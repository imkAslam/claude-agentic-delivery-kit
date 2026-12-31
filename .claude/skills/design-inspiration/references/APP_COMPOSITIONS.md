# App compositions: ways to build a screen that is not cards over a table

Used at G1 for the layout variants of the two most important screens (define-brand → SKILL Step 2a) and for every other key screen inside the app. Pick by **what the user came to do**, not by what the data looks like.

**The default template** is a row of equal metric cards over a table. Every product gets it, so it says nothing about this one. Use it only with a written reason next to the layout ("the owner compares five totals each morning before anything else"); "it is a dashboard" is not a reason.

## 1. The catalogue
| # | Composition | What is biggest, and the reading order | Fits when | Avoid when |
|---|---|---|---|---|
| 1 | **Worklist first** | The list of things waiting for this user, grouped by what to do next; totals are one quiet line or the group headings | The day is a stream of cases, orders or approvals | There is nothing to act on, only to watch |
| 2 | **Focus queue** | One item at a time, full width, with its decision buttons; "4 of 12" and the next items are small | Each item needs judgement: triage, review, approval, marking | Users pick their own order or compare items |
| 3 | **Split inbox** | A narrow list on the left, the open item on the right; the list never leaves the screen | Many items, opened one after another: messages, claims, patients | Items need the full width, or phones come first |
| 4 | **Timeline** | Time runs down or across the page; now is marked; events hang on it | The order of events is the story: a treatment, a shipment, an incident | Most items have no meaningful date |
| 5 | **Calendar or schedule led** | The day or week grid fills the screen; details open beside it | Time slots, people and rooms are the scarce thing | Bookings are rare |
| 6 | **Map led** | The map fills the screen; a list follows what the map shows | Where something is decides what happens next: fleets, sites, homes | Location is only an address field |
| 7 | **Canvas with inspector** | The thing being worked on (image, plan, document, floor) in the middle; tools on one side, properties on the other | The user makes, measures or marks something | The work is filling in fields |
| 8 | **Board by stage** | Columns are the real stages; cards move; a full column is the warning | Work moves through few, known stages and the hold-ups matter | More than about 7 stages, or hundreds of items per stage |
| 9 | **Narrative summary** | A few written sentences with the numbers inside them, then the evidence below | The reader wants "how are we doing, and why": owners, clients, weekly checks | Users act on single records all day |
| 10 | **Comparison** | Two to four options or periods side by side, differences marked, the choice at the bottom of each | The job is choosing or spotting change: quotes, plans, before and after | There is one item, or more than about five |
| 11 | **One number and its cause** | One large figure or chart, what moved it underneath, and one action | A single measure decides the day: cash left, stock at risk, occupancy | Several measures matter equally |
| 12 | **Record as a page** | The person, patient or asset at the top as a real header, the current state next, history below; no tabs until needed | Users live inside one record for minutes | Users jump between records every few seconds |

Combine at most two (for example worklist first + split inbox), and say which one leads.

## 2. What makes two layouts different
Two variants of a screen differ in **at least three** of these. A new colour, or the same blocks in another order, is the same layout.
| Question | Examples |
|---|---|
| What is biggest? | the list · one item · the chart · the calendar · a sentence |
| Where does the eye go first, second, third? | the next patient → the reason → the action |
| How do you move around? | sidebar · top tabs · a list that stays open · command bar · steps |
| How dense is it? | 6 items with detail · 25 compact rows · one item |
| Where does the detail open? | in place · beside the list · a page of its own |

## 3. Boxes
Start with no boxes: headings, space and one divider hold most screens together. Add a container only when the thing inside can be moved, opened or acted on as a whole.
