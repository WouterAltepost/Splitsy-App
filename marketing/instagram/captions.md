# Splitsy on Instagram: batch 1

Handle **@splitsy.app**. English. Premium, a little cheeky, never pushy about drinking.
Images are in `export/posts/<post>/` (carousel slides numbered in order) and `export/stories/`: PNG, exactly 1080 × 1350 (posts) and 1080 × 1920 (stories), rendered at 2× and downscaled, so Instagram doesn't resample them. Upload the files as they are; don't send them through WhatsApp or anything else that recompresses.

**Content rules (apply to every caption, comment reply and story):**
- Never write the brand name of the famous Irish stout, never tag its accounts or use its hashtags, and never put its harp or G artwork in our own graphics. Real phone screenshots show the glass as scanned (print included); that's Wouter's call (12 Nov 2026).
- Don't push drinking more, faster or more often. Talk about the quality of the split.
- Mention 18+ where it fits.

---

## Posting order and schedule

**Splitsy went live on the App Store on 18 Nov 2026**, so the launch post (10) takes the next slot and 09 "Coming soon" is dropped. Pin post 10 to the top of the profile (••• on the post → Pin to your profile) so it stays first while the rest of the batch follows. Instagram puts the newest post top-left, so after post 08 the grid reads:

| | | |
|---|---|---|
| 08 Hold the crown | 07 Skill, measured | 06 Find a proper pour |
| 05 Your crew | 04 So close | 10 Out now (pinned, so it also shows first) |
| 03 The map | 02 How it works | 01 Split the G |

| When (CET) | Feed | Story |
|---|---|---|
| Mon 16 Nov, 18:30 | 01, then 02, then 03 (done) | S1 poll (done) |
| **Wed 18 Nov**, 18:30 | **10 Out now**, then pin it | **S0 launch note**, then straight after it **S4 out now** with a link sticker to the App Store page |
| Thu 19 Nov, 18:30 | 04 So close | S2 quiz (post the answer as a story the next day) |
| Sat 21 Nov, 12:00 | 05 Your crew | |
| Mon 23 Nov, 18:30 | 06 Find a proper pour | |
| Wed 25 Nov, 18:30 | 07 Skill, measured | |
| Fri 27 Nov, 17:00 | 08 Hold the crown | S3 who's on top (link sticker to the App Store page) |

Early evening on weekdays and midday at the weekend are good defaults. Move posts around once Insights shows when your followers are actually online.

---

## Photos and phone screenshots

Most posts use Wouter's own iPhone screenshots exactly as taken (`screens-device/`): the scan, the score, the Europe and Amsterdam maps, the filters, the favourites and the bar page. The maps, filters and favourites were retaken on 15 Nov 2026, after Café Vrijdag left the map; the crown on post 08 is now Dopey's Elixer's. The bar page is shown without its Google Maps photo (it shows strangers): that slide is cropped, not edited. The crew leaderboards (posts 05, 09 and S3) are Simulator captures with made-up names, because the real crew screenshot shows faces and real names. Only the pint photo on posts 01 and S1 (`photos/pint-1.jpg`) has the glass print removed (`tools/retouch/clean_pint.py`).

---

## Instagram settings (alcohol-related content)

Splitsy isn't an alcohol brand, but every post is about pints, and the app is 18+. Set the account up as an adults-only account:

1. **Switch to a professional account.** Settings and activity → Account type and tools → Switch to professional account. Choose **Creator** or **Business**, category "App page".
2. **Set a minimum age of 18.** Settings and activity → For professionals (or Business tools and controls) → **Minimum age** → Default **18+**. Instagram also lets you set an age per country, which overrides the default for that country. For Europe, 18 everywhere matches the app. If you ever target the US, add **United States: 21**. Under-age and logged-out visitors then can't see the profile or posts. That costs some reach, and it's the right trade for an 18+ app.
3. **Paid promotion.** If you ever boost a post, target **18+** at minimum and only countries where promoting alcohol-related content is allowed. Meta requires alcohol ads to target 18+ at least, with higher ages or bans in some countries.
4. **Branded content.** Don't tag breweries or pubs as paid partners. If you ever do a real partnership, set the branded-content minimum age when posting. It can't be added afterwards: you'd have to delete the post and post it again.
5. **Bio:** "Split the G. Get a score. Stout, crews and the perfect pour. 18+ · Out now on iPhone ↓" with the App Store page as the bio link.
6. **Alt text:** when posting, go to Advanced settings → Accessibility → Write alt text, and paste the alt text below. Each carousel slide gets its own.

The menu names above are as of late 2026 and Instagram moves them around. Search Settings for "Minimum age" if the path differs.

---

## Hashtags

Use the base set on every post and add the post's own tags. That keeps each post at about 8 to 10 hashtags.

**Base:** `#splittheg #stout #pubculture #perfectpour #newapp #iphoneapp`

Avoid brand hashtags, and anything about volume or speed (`#pintoftheday`, `#drinkup`, `#chug…`).

---

## 01 · Split the G (single)

**Caption**
> One sip. One line. One score.
>
> After the first sip, the line between the stout and the head should sit right in the middle of the G. Splitsy is the app that tells you how close you got: snap your pint, and it measures the line and gives your split a score from 0 to 100.
>
> Coming soon to iPhone. 18+.

**Extra tags:** `#pubnight #irishpub`

**Alt text:** A pint of stout on a dark wooden bar, with an iPhone in front showing Splitsy's score screen: 93, "So close". Text: "Split the G. Snap your pint after the first sip. Get a score."

---

## 02 · How it works (carousel, 5 slides)

**Caption**
> How to split the G, in three steps.
>
> 1. Take your first sip, then snap the pint in the Splitsy scanner. It tags the bar you're at.
> 2. Splitsy finds the G and the line between the stout and the head.
> 3. You get a score from 0 to 100, plus exactly how far off you were.
>
> Same rules for every pint, no arguing at the table. Take your time: Splitsy scores the split, never the speed. 18+.

**Extra tags:** `#howto #pubgames`

**Alt text**
1. Three iPhones side by side: a photo of a pint ready to use, the scanner finding the G with green corner brackets and a green scan line, and a score of 93. Labels: "1 Sip, then snap", "2 We measure", "3 You score". Title: "Split. Scan. Score."
2. The Splitsy scanner showing a photo of a pint on a wooden bar, tagged "At: Café Vrijdag", with Retake and Use photo buttons. Title: "Sip, then snap."
3. The scanner measuring the pint: green corner brackets around the glass, a green scan line and "Finding the G…". Title: "We measure the line."
4. A score screen showing 93, "So close", with the measured line drawn just above the gold dashed target and "Not there yet: the line is 15% of a G above the split". Title: "Get your score."
5. Text: "Quality, not quantity. One good pint, poured right and split clean, beats a table full of rushed ones. Splitsy scores the split, never the count. 18+, for adults of legal drinking age."

---

## 03 · The map (single)

**Caption**
> 2,000+ stout bars on the map so far, from Dublin and London to Amsterdam, Paris, Barcelona and Madrid.
>
> Zoom out and see Europe by city. Zoom in and every stout bar around you shows up.
>
> Which city should we fill in next?

**Extra tags:** `#pubs #europe #citybreak`

**Alt text:** Two iPhones with the Splitsy map. Left: Europe with bar counts per region, 361 in Ireland, 1,660 in Britain, 72 and 9 in the Low Countries, 67 in Paris, 61 in Madrid, 45 in Barcelona and 19 in Berlin. Right: Amsterdam with stout bars as pins. Text: "The map. 2,000+ stout bars. Zoom out for Europe. Find the best-rated stouts in your city."

Note: the bar count comes from the live map on 12 Nov 2026 (2,148 bars). "2,000+" stays true as it grows.

---

## 04 · So close (carousel, 2 slides)

**Caption**
> 93. So close.
>
> A real split, straight from the app: the line sat 15% of a G above the middle. Respectable. Not dead centre.
>
> Five ways a split can go: 100 Perfect split · 85–99 So close · 65–84 Solid · 40–64 Not bad · 0–39 Missed the G.
>
> Where do your splits usually land? Drop your tier below 👇

**Extra tags:** `#pubquiz #goals`

**Alt text**
1. A big "93" and "So close" next to a tilted iPhone showing the same score for a scanned pint. Text: "A real split. The line sat just above the middle of the G. Dead centre is 100, and it turns gold."
2. A list of Splitsy's score tiers: 100 Perfect split (dead centre of the G) in gold, 85 to 99 So close, 65 to 84 Solid, 40 to 64 Not bad, and 0 to 39 Missed the G. Title: "Where do you land?"

---

## 05 · Your crew (carousel, 3 slides)

**Caption**
> Splitsy is better with your crew.
>
> Start a private crew with your friends and you're in a round straight away: a live leaderboard, a deadline, and a winner at the end. Every split at a bar adds its score to your points, so a clean 92 counts for double a sloppy 45.
>
> Set a prize if you like (ours: loser picks the next bar), or challenge a mate to a duel.

**Extra tags:** `#friends #pubgames`

**Alt text**
1. Two iPhones. Left: a round leaderboard with a podium, Sam first on 311 points, you second on 302, Noor third on 238, ending in 2 days 3 hours. Right: the crew page of Thursday Club with its leaderboard. Title: "One leaderboard. One winner."
2. A crew leaderboard in points: Sam de Vries 311 (4 splits, best 100), Daan Visser 302, Noor Bakker 238, Joris Jansen 182, Eva Smit no splits yet. Title: "Every split counts."
3. A winner screen: Noor won September Showdown with 431 points, wearing a gold crown, prize: bragging rights. Title: "Someone gets the crown."

---

## 06 · Find a proper pour (carousel, 4 slides)

**Caption**
> Find a proper pour.
>
> Every stout bar on the map has a pour rating (rate the pour, not the pub). Filter for a terrace, football, food or live music, get directions, or plan a night there with your crew.
>
> 2,000+ bars so far, and Splitsy goes looking for more wherever you open the map in Europe.

**Extra tags:** `#pubs #amsterdam #citybreak`

**Alt text**
1. Two iPhones. Left: the Splitsy map of Amsterdam with stout bars as pins, Dopey's Elixer rated 9.5 and wearing a crown. Right: the filter sheet: Top rated, Favourites (on), Terrace, Football, Serves food and Live music. Title: "Find a proper pour."
2. A bar page for Dopey's Elixer in Amsterdam: pour rating 9.3 out of 10 from 3 ratings, Directions and Plan here buttons, and "Crown: 100 to beat". Title: "Rate the pour."
3. Two iPhones. Left: the filter sheet with Favourites switched on and a "Show 5 bars" button. Right: the map with the "Your favourites" panel: Weber, Café Helmers, Dopey's Elixer (9.5), De Brabantse Aap and Parck. Title: "Terrace? Food? Sorted."
4. A dotted map of western Europe with glowing gold clusters at Dublin, London, Amsterdam, Brussels, Paris, Berlin, Barcelona and Madrid. Title: "From Dublin to Madrid. 2,000+ stout bars so far, and growing wherever you open the map."

---

## 07 · Skill, measured (carousel, 3 slides)

**Caption**
> Every split at a bar adds its score to your points. A clean 92 is worth double a sloppy 45, so the better you split, the faster you climb your crew's leaderboard.
>
> Plus badges to earn: Clean split, Perfect split, Hat-trick, Five bars and Crowned. All about how well you split, never how many pints you've had.

**Extra tags:** `#skill`

**Alt text**
1. Two iPhones: the scanner finding the G on a pint, and the score screen showing 93. Title: "Skill, measured. Every split adds its score to your points. A clean 92 is worth double a sloppy 45."
2. A sum: a sloppy split scores 45, a clean split adds 92, your points: 137, live on your crew's leaderboard. Title: "Better splits, bigger points."
3. Five badges with their rules: Clean split (85 or more), Perfect split (a perfect 100), Hat-trick (three 85+ splits in a row), Five bars (65+ at five bars) and Crowned (hold a bar's crown in your crew). Title: "Earned, not handed out."

---

## 08 · Hold the crown (single)

**Caption**
> Every bar has a best split in your crew. Hold it, and the crown on your crew's map is yours. Only your crew sees it.
>
> Until a mate splits it better.
>
> Want it more personal? Challenge a crew mate to a duel: 24 hours or a week, best single split wins.

**Extra tags:** `#localpub #challenge`

**Alt text:** An iPhone with the Splitsy map of Amsterdam, a gold ring around Dopey's Elixer's pin, rated 9.5 and wearing a crown. Text: "Crew crowns. Hold the crown. Your crew's best split at a bar wears the crown on your map. Only your crew sees it. Until a mate splits it better."

---

## 10 · Out now (carousel, 2 slides) · launch, 18 Nov 2026

**Caption**
> Splitsy is out now on the App Store.
>
> Snap your pint after the first sip and see how well you split the G. Start a crew, settle it on a private leaderboard, and find a proper pour on the map, from Dublin to Madrid.
>
> Free, link in bio, or search "Splitsy". Take your time: it's about the split, not the pints. 18+ only.

**Extra tags:** `#outnow #appstore #newapp`

**Alt text**
1. The Splitsy app icon, a pint of stout, above three iPhones: the map of Amsterdam with stout bars, a score of 93, and the Thursday Club crew leaderboard. Text: "Splitsy for iPhone. Out now. Free on the App Store, across Europe. 18+."
2. Three numbered steps. 1, Get Splitsy: free on the App Store, search "Splitsy". 2, Start a crew: invite your mates with a code, your first round starts straight away. 3, Split the G: at the bar, after the first sip, snap it and get your score. Small print: "Free · 18+ · iPhone · In the EU, the UK, Norway, Switzerland and Iceland." Title: "Your first split, in three steps."

---

## 09 · Coming soon (single) · not posted: the app launched first

**Caption**
> Splitsy is coming to the App Store.
>
> Scan your split, start a crew, find a proper pour across Europe. Follow @splitsy.app and turn on notifications to hear the moment it lands.
>
> 18+ only.

**Extra tags:** `#comingsoon #appstore`

**Alt text:** The Splitsy app icon above three iPhones: the map of Europe, a score of 93, and a crew leaderboard. Text: "Splitsy for iPhone. Coming soon. Follow @splitsy.app for the App Store launch. 18+."

---

## Stories

Upload from `export/stories/`. The dashed boxes you saw in review mark where to drop the sticker; the export has no boxes (render with `REVIEW=1` to see them).

**S1 · Poll** (`s1-poll.png`)
- Poll sticker in the marked space: **"Can you split the G?"**, options **"Every time 😎" / "Working on it"**.
- Alt text: A pint of stout on a dark wooden bar. Text: "Be honest. Can you split the G?"

**S2 · Quiz** (`s2-quiz.png`)
- Quiz sticker: **"What did this split score?"**, options **78 / 93 / 100**. The correct answer is **93**.
- Next day, a plain text story: "It was 93: So close. The line sat 15% of a G above the split."
- Alt text: A scanned pint with the measured line drawn just above the gold dashed target line. Text: "Quiz. Guess the score."

**S3 · Who's on top?** (`s3-leaderboard.png`)
- Add a link sticker to the App Store page.
- Alt text: An iPhone showing a crew round leaderboard with a podium: Sam first on 311 points, you second on 302, Noor third on 238. Text: "With your crew. Who's on top? One round, one leaderboard. Every split adds its score to your points. Out now on the App Store."

---

**S0 · Launch note** (`s0-launch-note.png`) · launch day, 18 Nov 2026, posted just before S4
- No stickers: the text is the story. Post S4 right after it, so the next tap lands on the link.
- Alt text: A note in gold and cream serif type on a dark background: "Ladies and gentlemen, the moment you have all been patiently waiting for has come. Your patience will not go unnoticed. Good things settle in their own time, and this one has finally found its line. The Splitsy team."

**S4 · Out now** (`s4-out-now.png`) · launch day, 18 Nov 2026
- Link sticker in the marked space (below the phones): the App Store page, with the sticker text "Get Splitsy". Copy the link from the App Store app (Share → Copy Link).
- Alt text: The Splitsy app icon above three iPhones: the map of Amsterdam, the scanner finding the G on a pint inside its green frame, and a crew leaderboard. Text: "Splitsy for iPhone. Out now. Free on the App Store. 18+."

---

## Ideas for the next batches

- **Reels** from Simulator screen recordings (`xcrun simctl io booted recordVideo`): the loading pour animation, and the scan reveal with the lines drawing and the score counting up. Motion will likely beat any still post.
- **City spotlights:** "Stout in Barcelona", "…in Madrid", built from the map data.
- **"How the score works":** the AI only measures, and plain maths decides the score, so no pint gets a friendly judge.
- **"Split of the week":** reposts from users, with permission, with unbranded glasses or the G out of shot.
- **Crew prize ideas** that aren't about drinking: loser picks the next bar, loser books the table, winner names the crew for a month.
- **More real photos:** a few more pints (ideally a real 100) and a crew night would warm up the grid. See "Photos" below.
