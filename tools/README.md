# Site tooling

* [Release news](#release-news) — news posts generated from GitHub releases
* [Publications tooling](#publications-tooling) — keeping the Research page up to date

# Release news

`release_news.rb` turns the GitHub releases of related projects into news posts
in `_posts/`, so they show up on the [News](../news.html) and
[Announcements](../announcements.html) pages.

| Short name | Repository |
|------------|------------|
| Snap! | [jmoenig/Snap](https://github.com/jmoenig/Snap/releases) |
| BJC Curriculum | [bjc-edc/bjc-r](https://github.com/bjc-edc/bjc-r/releases) |
| Snap! Community | [snap-cloud/snapCloud](https://github.com/snap-cloud/snapCloud/releases) |
| Snap! Manual | [snap-cloud/manual](https://github.com/snap-cloud/manual/releases) |

(Edit `REPOS` at the top of the script to change the list.)

```sh
ruby tools/release_news.rb --dry-run   # list the posts that would be created
ruby tools/release_news.rb             # create them
```

It needs only Ruby's standard library. Set `GITHUB_TOKEN` (e.g.
`GITHUB_TOKEN=$(gh auth token)`) if you hit GitHub's anonymous rate limit.

Each post is titled `[short name] Update: [release title]`, dated when the
release was published, and contains the release notes. A release is skipped if
it is a draft, has no release notes, or has a title that is just a timestamp
(e.g. `2026-12-20T00-35-36`).

Parts of the release notes that are too technical for a news post are left out:
sections headed "What's Changed", "PR Log", "PR Changelog", or "New
Contributors", and any "Full Changelog" line. A release with nothing left after
that is skipped too. The lists are `EXCLUDED_SECTIONS` and `EXCLUDED_LINES` in
the script; `MORE_LINKS` adds a closing link to every post for a repository
(BJC Curriculum posts link to the curriculum's development updates page).

**Which releases become posts:** `release_news_state.json` records the newest
release seen for each repository. The first time a repository is seen, its most
recent 10 postable releases are backfilled (`--backfill N` to change that).
After that, only releases published since the recorded one become posts. So:

* Generated posts are ordinary files — edit or delete them freely. They are
  never overwritten, and a deleted post won't come back.
* To redo the backfill for a repository, remove its entry from
  `release_news_state.json` (existing post files are still left alone).

The [Release news workflow](../.github/workflows/release-news.yml) runs the
script every Tuesday, commits any new posts to `main`, and starts the Pages
deploy. It can also be run by hand from the Actions tab.

# Publications tooling

Helpers for keeping the [Research page](../research.html) up to date. The page
renders `_data/publications.yml`; these scripts help you **pull** candidate
publications from scholarly sources, **review** them interactively, and **append**
the ones you keep — without ever clobbering the hand-written comments and section
headers in the data file.

```
fetch_publications.py  ->  candidates.json  ->  review_publications.py  ->  _data/publications.yml
                                                                       \->  excluded_publications.yml
```

Once a paper is either published or excluded, the tools never surface it again.

## Setup

```sh
pip install -r tools/requirements.txt   # just PyYAML
```

Run everything from the repo root.

## 1. Fetch candidates

```sh
# Crossref (default), built-in BJC query set:
python3 tools/fetch_publications.py

# Search by title and/or by author (both repeatable):
python3 tools/fetch_publications.py \
    --query "beauty and joy of computing" \
    --author "Michael Ball" --author "Dan Garcia"
```

This writes `tools/candidates.json` (git-ignored), already:

* **relevance-filtered** to BJC-team work (broad "beauty/joy/snap" hits in Latin
  prose, chemistry, etc. are dropped — see `is_relevant`),
* **deduped** against both `_data/publications.yml` *and*
  `excluded_publications.yml`, so nothing you've already decided comes back, and
* **sorted most-recent-first**.

### Sources

| Source | Flag | Notes |
|--------|------|-------|
| **Crossref** | *(default)* | The authoritative DOI registry — every hit is DOI-verified, which doubles as *paper verification*. Precise `query.title` / `query.author` search. |
| **DBLP** | `--source dblp` | Great CS-venue coverage, but its search API may be unreachable behind some networks/proxies. |

We deliberately do **not** scrape Google Scholar (no API, blocks bots) or ACM DL
(auth required for bulk metadata). `--author` is Crossref-only.

> Crossref often omits abstracts for conference papers, so those candidates have
> an empty abstract. Add one during review if you want it shown on the page.

### Working offline / behind a network policy

Save an API response elsewhere and parse it locally (repeatable, takes precedence
over the network):

```sh
python3 tools/fetch_publications.py --from-file crossref_response.json
python3 tools/fetch_publications.py --source dblp --from-file dblp_response.json
```

## 2. Review candidates

```sh
python3 tools/review_publications.py
```

Each candidate is shown one at a time. Controls:

| key | action |
|-----|--------|
| `a` | accept as-is → `_data/publications.yml` |
| `s` | skip → recorded in `excluded_publications.yml` (won't resurface) |
| `e` | edit fields, then accept |
| `b` | go back one |
| `w` | write accepted + excluded, then quit |
| `q` | quit without writing |

**Progress is saved after every decision** to `tools/.review_state.json`
(git-ignored), so you can quit and resume — already-reviewed candidates are
skipped next run (use `--review-all` to revisit them).

## The "external work" flag

A publication with **no BJC-team authors** is external work (e.g. a third-party
adaptation of BJC, or Jens Mönig's solo Snap! design papers). Mark these with:

```yaml
- title: '...'
  external: true   # renders an "external work" badge; filterable on the page
  ...
```

The Research page shows an *external work* badge and an **All work / BJC team /
External work** filter driven by this field.

## Verify before committing

```sh
git diff _data/publications.yml
bundle exec jekyll build
```

## Files

| file | purpose |
|------|---------|
| `fetch_publications.py` | pull + normalize + relevance-filter + dedupe candidates |
| `review_publications.py` | interactive, resumable accept/skip/edit → append |
| `pubs_common.py` | shared YAML load / dedupe / safe-append helpers |
| `excluded_publications.yml` | reviewed-and-rejected papers (committed; skipped by fetch) |
| `requirements.txt` | Python dependencies |
| `candidates.json` | fetch output (git-ignored) |
| `.review_state.json` | resumable review progress (git-ignored) |
