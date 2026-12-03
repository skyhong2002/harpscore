---
title: DMing Studio sources
summary: Sources, timestamps and scope for nine harmonica lessons, with sampling verification tracked separately.
---

# DMing Studio lesson sources

On 2026-11-02, at the user’s request, we selected bass, chord and chromatic harmonica lessons from the [DMing Studio channel](https://www.youtube.com/channel/UCJ6wX_ZWY46UzQMYT25MwiA). The lessons by 蔡明憲 / DMing Studio were selected for tone and technique. HarpScore’s documentation and playback checks are independent of the teacher.

## Acquisition and scope

For all nine videos, yt-dlp retrieved the zh-TW WebVTT tracks listed as regular YouTube captions. Automatic translation was outside this review. A regular caption track can still contain errors. The review read the captions and surrounding explanations. It did not establish a complete audiovisual review, observations of every technique or listening validation of samples.

For applicable principles see [Harmonica tone and technique](../rules/harmonica-performance.md). For pitch, cuts, SF2 and MuseScore checks, see [Sampling and playback](../guide/sound-sampling.md). Treat descriptions of embouchure, throat motions and sounds as the teacher’s methods, with variation by instrument, player and genre. The pieces and rhythmic patterns in the lessons are examples.

| Source | Topic and video | Published | Reviewed timestamps | Rules |
| --- | --- | --- | --- | --- |
| DM01 | [Bass tone](https://www.youtube.com/watch?v=tZ2sLIl_nxw&t=19) | 2021-07-28 | 0:19–1:43, 1:58–2:54 | A22–A23 |
| DM02 | [Bass throat articulation](https://www.youtube.com/watch?v=C8q0lNLi9kM&t=32) | 2021-08-11 | 0:32–1:52 | A24 |
| DM03 | [Chord si-cha](https://www.youtube.com/watch?v=QQ-JnW8LKqM&t=19) | 2021-07-07 | 0:19–1:29, 2:08–2:40 | A25 |
| DM04 | [Chord accents](https://www.youtube.com/watch?v=A1w1usba1q8&t=20) | 2021-08-04 | 0:20–1:38 | A26 |
| DM05 | [Chord throat sounds](https://www.youtube.com/watch?v=pciczRgPbF0&t=46) | 2021-08-18 | 0:46–1:31, 3:25–3:40 | A27 |
| DM06 | [Chromatic tongue articulation](https://www.youtube.com/watch?v=AiXQzo7MWZE&t=15) | 2021-07-10 | 0:15–1:15 | A18 |
| DM07 | [Chromatic throat articulation](https://www.youtube.com/watch?v=kdjUGMIDPIE&t=18) | 2021-07-24 | 0:18–1:14, 3:31–3:49 | A19 |
| DM08 | [Chromatic embouchure](https://www.youtube.com/watch?v=OUeLj0xmFPg&t=24) | 2021-07-31 | 0:24–1:44, 3:06–3:49 | A20 |
| DM09 | [Chromatic throat vibrato](https://www.youtube.com/watch?v=5fngJzIIxeU&t=20) | 2021-08-07 | 0:20–0:52, 2:17–2:51, 4:56–5:22 | A21 |

## Locate demonstrations

- For DM01, the user identified bass around 1:17. Captions at 1:14–1:16 announce a deeper sound, and the next explanation starts at 1:23. Verify sample pitch and octave separately. The thinner sound around 2:19–2:25 is a contrast, so keep it distinct.
- For DM03, the user’s link starts at 3:09 but captions indicate speech until about 3:10.306. Demonstration follows and explanation resumes around 3:34.596. Check the audio attack before cutting a chord sample.
- For DM08, 2:09.157–2:13.725 describes a clearer low-register embouchure, followed by demonstration until about 2:21.632. Label the conditions of samples from contrasting sections.
- A gap in the captions only establishes that the track has no text there. Check audio for speech, accompaniment and exact boundaries.

## Reproduce and store captions

Substitute the video ID from the table. Use a local source folder of your choice. It is not a dependency of the portable skill.

```sh
caption_dir="${TMPDIR:-/tmp}/harpscore-captions"
mkdir -p "$caption_dir"
yt-dlp --skip-download --write-info-json --write-subs \
  --sub-langs zh-TW --sub-format vtt \
  -P "$caption_dir" -o '%(id)s.%(ext)s' \
  'https://www.youtube.com/watch?v=VIDEO_ID'
```

Original captions and acquisition records were stored in the ignored checkout directory `.openai/local/dming-sources`. They are outside the site and skill packages. If regular captions are unavailable, check available tracks and identify any automatic or translated ones separately. Record acquisition failures such as HTTP 429 without repeatedly trying or reconstructing transcripts from titles.

The original VTT hashes identify the files reviewed. A hash match verifies file identity only.

| Source | VTT SHA-256 |
| --- | --- |
| DM01 | `cfac5dcee78573b56349ed2bc04f72658848f8fe74652e5a30727098119880a4` |
| DM02 | `fc7d22a25d6f17a513eb747682ce05fa3b41863a77a89101eb22290ef8ca53ce` |
| DM03 | `7fefd39fc0ab5d8267b02ebd3a21cb9bb17dae02e1b1817427424197ef3be331` |
| DM04 | `af4aa380ab7cddee5f081e10ba0b43e99212c5e45ecaff0e0f5dd3014017c54e` |
| DM05 | `a340c3c1830558373040a947a3a3fb96b75586883ea738bb5114f3954b61a7d0` |
| DM06 | `bba91883e6ffd52d7dc9ba176edbaaf74b1710604c4fcc95f722f9e1abd22296` |
| DM07 | `316f5350a2bc50ac8e84683618a902f4cf2f0a1559c4d825ac8f72c32ad0da4d` |
| DM08 | `9dc245515a87ba1cbe3a8c6df436d51dd8387acf2901765f96dd8afaaaf6057d` |
| DM09 | `a518c2ae68ae8b4545d88f805149324f5c71739dc52758084879a858a24dbb6f` |

## Rights and evidence

The public documentation contains HarpScore’s own principles and source index. Full third-party captions, recordings and derived patches remain outside publication. Distinguish downloading, reading captions, cutting local samples, redistribution and listening. The video metadata does not establish redistribution rights for the patches. Keep local trials outside the MIT distribution and record future licenses according to their actual scope.
