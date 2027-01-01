# Bets — design

Status: draft for Madhav's approval · 2027-01-01

## Why

The crew already runs challenges ("Gym, 5 days a week"). Madhav wants friends to be able to **bet** on
them, and on anything else, with a **dare** as the stake — never money. The point of the feature is
that the dare actually happens: the app decides (or collects) the result, chases the loser, and only
calls the bet finished when there's a photo or video proving the dare was done. A finished bet leaves a
picture behind that shows it's over and settled.

## Goals

- Bets with two sides: one-on-one, one-on-many, many-on-many.
- Two kinds: **challenge bets** (tied to a challenge, settled automatically from check-ins) and **free
  bets** (about anything, settled by both sides agreeing or by a judge).
- The stake is a **dare** (free text). Losers must post **proof** (photo or short video); a winner or the
  judge accepts it. Then the bet is stamped **Done ✓**.
- A finished bet produces a **Done card**: the proof with a "Done ✓" stamp, the sides and the dare, which
  can be saved or shared, and shows up in Memories.
- Public to the crew by default; the creator can tick **Keep it secret**.

## Non-goals

- Money, points, coins, odds, payments, "wallets". Nothing that looks like gambling.
- Spectators betting on other people's bets.
- Leaderboards / win-loss records (could come later).
- iOS push (iOS still has no push; iPhone users see everything in the app).

## Anti-goals (it fails if…)

- …someone can be put on a side, or made a judge, without agreeing.
- …a loser can make a bet disappear by deleting or leaving something.
- …a secret bet leaks to anyone outside it (the server enforces this, like event privacy).
- …it reads as gambling in the UI (no ₹, no "stake", no "odds" wording; it's "bet" and "dare").

## Words

- **Side A / Side B** — the two teams. The creator is always on side A.
- **Dare** — what the losing side has to do. Free text, e.g. "50 push-ups", "buy chai for everyone".
- **Proof** — a photo or short video a loser posts showing they did the dare.
- **Judge** — a crew member on neither side who decides a free bet.
- **Decider** — how a bet gets its result: `auto` (challenge bets), `agree` (both sides agree) or
  `judge`.

## How a bet goes

```
 waiting ──(everyone accepts)──▶ live ──(challenge ends / deadline passes)──▶ deciding
    │                                                                          │
    └─(someone declines / time runs out)─▶ called off                          ├─(even)──▶ even (nobody owes)
                                                                               ├─(sides disagree)─▶ disputed ─(judge decides)─┐
                                                                               └─(winner known)──▶ dare owed ◀───────────────┘
                                                                                                     │
                                                                          (every loser's proof accepted, or winners "let it go")
                                                                                                     ▼
                                                                                                   done ✓
```

### 1. Creating

From the **+** sheet (new **Bet** tile), from **Crew → Bets**, or from a challenge's **Bets** section
(which pre-fills the challenge). Fields:

- **What's the bet?** — title, e.g. "Who skips gym first", "India wins Sunday". Optional emoji.
- **Challenge** (optional). Picking one makes it a challenge bet. Only challenges I'm an accepted member
  or owner of, and that haven't reached their last day.
- **Side A**: me, plus any teammates I add. **Side B**: one or more people.
  For a challenge bet, only people who are in that challenge (owner or accepted).
- **Dare** — required.
- **Free bets only:** **Deadline** (date + time, in the future) and **Who decides?** —
  "Both sides agree" (default) or "A judge" + pick one person not on either side.
- **Keep it secret** — off by default.

### 2. Accepting

Everyone named — both sides' members other than the creator, and the judge — gets an invite and
taps **Accept** or **Decline**. The bet goes **live** only when all have accepted. If anyone declines,
the bet is **called off** and everyone in it is told (the creator can make a new one). If the
challenge ends or the deadline passes while someone hasn't answered, it's called off too.
While waiting, the creator can cancel it. Once live, nobody can delete it, except the admin for bets the
admin can see (secret bets stay hidden from the admin too; the admin gets no special visibility).

### 3. Getting the result

**Challenge bets (auto).** Once the challenge's last day is over (calendar timezone), the server counts
each person's check-ins between the challenge's start and end days. A side's score is the **average per
person**, so a team of 2 can take on a team of 4. Higher score wins; equal is **even**. If the
challenge's end day is changed, the bet follows it. Someone who leaves the challenge loses their
check-ins (existing behaviour), so they count as 0. If the challenge is deleted, its bets are called off
and everyone in them is told.

**Challenge locks while it has live bets** *(builder's call, to keep the anti-goal)*. While a challenge
has a bet that is waiting or live, its owner can't delete it, change its start/end days, or remove
anyone who is in one of its bets; the app explains why ("2 bets are running on this"). Check-ins stay
open until the end of the day **after** the last day (one day to log late), then freeze; results are
counted at that point. Once a result exists (dare owed or done), deleting the challenge doesn't undo the
bet — the bet keeps its own copy of the title and final scores.

**Free bets — both sides agree.** After the deadline, everyone in the bet is asked "Who won?" with three
answers: *Side A*, *Side B*, *Even*. Any member can answer for their side; their side's latest answer
counts. When both sides' answers match, that's the result. If they differ, the bet is **disputed**, and
anyone in it can **Ask a judge**: pick a crew member not in the bet, who gets the same question and
whose answer is final (no accept step for a dispute judge; they can decline, and then someone picks
another).

**Free bets — judge.** After the deadline, only the judge is asked "Who won?". Their answer is final.

**Nobody answers** *(builder's call)*. If a free bet has no result 3 days after its deadline — one side
never answered, or the judge went quiet — anyone in it can **Ask a judge** (or pick a new judge), same as
a dispute. A dispute judge who hasn't answered in 3 days can be replaced the same way. People the admin
has deactivated drop out: their answers and pending proofs no longer count, and if a side has no active
members left the bet is called off.

### 4. Dare owed → proof → done

- Every member of the losing side has to post **their own** proof (photo or short video, optional
  caption), using the same upload as challenge photos.
- Each proof can be **accepted** or sent back with **Not enough** (optional note) by any winner or the
  judge. Sent back → the loser posts again.
- The bet is **Done ✓** when every loser has an accepted proof.
- Winners can also **Let it go** (one tap, any winner), which closes the bet as done without proof for
  whoever hasn't posted. Shown as "let off" on their line.
- **Even** closes the bet straight away: "Even — nobody owes a dare".

### 5. The Done card

When a bet reaches Done ✓, its detail screen shows a **Done card**: the first accepted proof (or a plain
colour card if everyone was let off), a big "DONE ✓" stamp, the bet title, "Madhav & Riya beat Hemang",
and the dare. A **Share** button saves it as a picture (to send on WhatsApp etc.).
Done bets also appear in **Memories** on the day they were finished, following the bet's visibility.

## Who sees what

- **Public bet (default):** everyone in the crew sees the card — title, sides, dare, status, result,
  proofs, the Done card. For a public challenge bet that includes the challenge's title and each side's
  final score, **not** the day-by-day check-ins or challenge photos (those stay private to the
  challenge).
- **Secret bet:** only the people on the sides and the judge (including a dispute judge once asked).
  Everyone else gets "not found", exactly like a hidden challenge.
- Pending invitees see the bet so they can decide.

## Reminders and notifications (Android push; in-app for everyone)

"In-app" means *(builder's call)*: the "needs you" dot on bet cards, plus a count badge on the **Crew**
tab in the dock whenever any bet needs me. No new notification inbox. iPhone users find out the next
time they open the app.

| When | Who | Text (roughly) |
|---|---|---|
| Invited | each invitee, judge | "Hemang wants to bet you: Who skips gym first. Dare: 50 push-ups" |
| Declined / called off | everyone in the bet | "The bet 'Who skips gym first' is off" |
| Live | everyone in the bet | "Bet on! Who skips gym first" |
| Deciding (free bet) | sides (agree) or judge | "Time's up: who won 'India wins Sunday'?" |
| Disputed | everyone in the bet | "You don't agree on 'India wins Sunday'. Ask a judge?" |
| Result | winners / losers | "You won! Riya owes you: 50 push-ups" / "You lost. Dare: 50 push-ups — post your proof" |
| Proof posted | winners, judge | "Riya posted proof for 'Who skips gym first'" |
| Proof sent back | that loser | "Hemang says not enough: 'do them on camera'" |
| Done | everyone in the bet | "Done ✓ Who skips gym first" |
| Reminder, every 2 days | anyone who owes a proof, or hasn't answered "Who won?" | "Still owe: 50 push-ups" |

Results, deadlines and reminders run in the server's existing scheduler pass (the one behind admin
notifications). It runs when someone is using the app, so a result may land a little after midnight or
the deadline, not to the second.

## Screens

- **Crew → Bets** (new row under Challenges): filter chips *Live · Dare owed · Done*. Each card: emoji +
  title, avatars for both sides in their colours ("Madhav vs Hemang, Riya"), the dare, a status chip,
  and a "needs you" dot when I have to accept, answer, post proof or review.
- **New bet** sheet (fields above).
- **Bet detail**: header, the two sides (with live scores for challenge bets), dare, decider, a short
  timeline, and one action area that depends on who I am and the state: Accept/Decline · Who won? ·
  Ask a judge · Post proof · Accept / Not enough on each proof · Let it go · Share Done card.
- **Challenge screen**: a **Bets** section listing that challenge's bets I can see, and **Place a bet**.
- **+ sheet**: a **Bet** tile next to Event, Plan, Trip, Photos.
- **Memories**: done bets on their finish day.
- Look and feel follow the existing app (Palette, HuddleTheme, dark mode); use the taste skill for UI.

## Shape of the build (for the builder)

- Backend: new migration with `bets`, `bet_people` (user, side `a`/`b`/`judge`, accept status, "who won"
  answer) and `bet_proofs` (upload fields, status pending/accepted/sent back, reviewer, note). New
  `routes/bets.js`, documented in `docs/api.md`. Visibility check in one place (like `canSee`), used by
  every bet route and by Memories. Settlement + reminders as one more step in the scheduler `tick`.
- App: `features/bets/` (model, list, detail, new-bet sheet, Done card), hooks into Crew, the challenge
  screen, the + sheet and Memories. Uploads via the existing Cloudinary signing.
- Tests: backend — challenge settlement maths (averages, even, leaver counts 0), agree/dispute/judge
  flows, proof accept/send back/let it go, secret bets invisible to outsiders (404), called-off paths,
  reminders not sent twice. App — status text and "needs you" logic.
- Builds on the unreleased Challenges work on main (PR #1). Both ship together in one **test build**
  (pre-release) before any real release.

## Left to the builder

Exact column names and endpoint shapes; reminder bookkeeping (how "every 2 days" is tracked); video
length limit (reuse the existing one); Done-card layout details; empty states and copy polish.
