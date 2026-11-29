#!/usr/bin/env python3
"""Daily & on-demand X liked-video sync into Jellyfin Other Videos/Twitter.

Strict privacy design:
- Uses mini Safari cookies bootstrapped and kept refreshed in a 0600 cookie jar.
- Never prints, logs, or persists X usernames, account handles, user IDs, cookies,
  tweet text/titles/URLs, or existing library filenames.
- Emits only anonymous aggregate status and counts.
"""

from __future__ import annotations

import argparse
import http.cookiejar
import json
import os
import re
import struct
import subprocess
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

TARGET_DIR = Path(
    os.environ.get(
        "TBD_X_LIKES_TARGET_DIR",
        "/Volumes/Bulk/Self-Hosted/Other Videos/Twitter",
    )
)
STATE_DIR = Path(
    os.environ.get(
        "TBD_STATE_DIR",
        str(Path.home() / "Runtime/to-be-downloaded/state"),
    )
)
COOKIE_JAR_PATH = STATE_DIR / ".x-session.cookies"
ARCHIVE_PATH = STATE_DIR / "x-likes-archive.txt"
STATE_JSON_PATH = STATE_DIR / "x-likes-state.json"

YT_DLP_PATH = Path(
    os.environ.get(
        "TBD_YT_DLP_PATH",
        "/Applications/TBD.app/Contents/Resources/bin/yt-dlp",
    )
)
FFMPEG_DIR = STATE_DIR / "bin"

X_BEARER = (
    "Bearer AAAAAAAAAAAAAAAAAAAAANRILgAAAAAAnNwIzUejRCOuH5E6I8xnZz4puTs"
    "%3D1Zv7ttfk8LF81IUq16cHjhLTvJu4FA33AGWWjCpTnA"
)
USER_AGENT = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
    "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.2 Safari/605.1.15"
)

# Fallback Likes GraphQL ID + features (used if dynamic JS discovery misses)
DEFAULT_LIKES_QUERY_ID = "IohM3gxQHfvWeI5E3b_bXQ"
DEFAULT_LIKES_FEATURES = {
    "rweb_tipjar_consumption_enabled": True,
    "responsive_web_graphql_exclude_directive_enabled": True,
    "verified_phone_label_enabled": False,
    "creator_subscriptions_tweet_preview_api_enabled": True,
    "responsive_web_graphql_timeline_navigation_enabled": True,
    "responsive_web_graphql_skip_user_profile_image_extensions_enabled": False,
    "communities_web_enable_tweet_community_results_fetch": True,
    "c9s_tweet_anatomy_moderator_badge_enabled": True,
    "articles_preview_enabled": True,
    "responsive_web_edit_tweet_api_enabled": True,
    "graphql_is_translatable_rweb_tweet_is_translatable_enabled": True,
    "view_counts_everywhere_api_enabled": True,
    "longform_notetweets_consumption_enabled": True,
    "responsive_web_twitter_article_tweet_consumption_enabled": True,
    "tweet_awards_web_tipping_enabled": False,
    "creator_subscriptions_quote_tweet_preview_enabled": False,
    "freedom_of_speech_not_reach_fetch_enabled": True,
    "standardized_nudges_misinfo": True,
    "tweet_with_visibility_results_prefer_gql_limited_actions_policy_enabled": True,
    "rweb_video_timestamps_enabled": True,
    "longform_notetweets_rich_text_read_enabled": True,
    "longform_notetweets_inline_media_enabled": True,
    "responsive_web_enhance_cards_enabled": False,
}

ID_IN_FILENAME_RE = re.compile(r"\[(\d{10,22})\]|\b(\d{15,22})\b")
MAIN_JS_RE = re.compile(
    r"https://abs\.twimg\.com/responsive-web/client-web(?:-legacy)?/main\.[A-Za-z0-9_-]+\.js"
)
LIKES_GQL_RE = re.compile(
    r'queryId:"([A-Za-z0-9_-]+)",operationName:"Likes"(?:,operationType:"query",metadata:\{featureSwitches:\[(.*?)\]\})?'
)


def _ensure_private_file(path: Path) -> None:
    try:
        os.chmod(path, 0o600)
    except OSError:
        pass


def _is_x_domain(domain: str) -> bool:
    d = domain.lstrip(".").lower()
    return d == "x.com" or d.endswith(".x.com") or d == "twitter.com" or d.endswith(".twitter.com")


def _extract_safari_cookies_to_jar() -> http.cookiejar.MozillaCookieJar:
    jar = http.cookiejar.MozillaCookieJar()
    safari_path = Path.home() / "Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies"
    try:
        data = safari_path.read_bytes()
    except OSError:
        return jar
    if len(data) < 8 or data[:4] != b"cook":
        return jar

    num_pages = struct.unpack(">I", data[4:8])[0]
    header_end = 8 + 4 * num_pages
    if len(data) < header_end:
        return jar
    page_sizes = struct.unpack(f">{num_pages}I", data[8:header_end])
    offset = header_end

    def _cstr(buf: bytes, start: int) -> str:
        if start < 0 or start >= len(buf):
            return ""
        end = buf.find(b"\x00", start)
        if end < 0:
            return ""
        return buf[start:end].decode("utf-8", errors="replace")

    for ps in page_sizes:
        page = data[offset:offset + ps]
        offset += ps
        if len(page) < 8:
            continue
        num_cookies = struct.unpack("<I", page[4:8])[0]
        if len(page) < 8 + 4 * num_cookies:
            continue
        coffsets = struct.unpack(f"<{num_cookies}I", page[8:8 + 4 * num_cookies])
        for co in coffsets:
            if co + 56 > len(page):
                continue
            chunk = page[co:]
            flags = struct.unpack("<I", chunk[8:12])[0]
            url_off, name_off, path_off, val_off = struct.unpack("<IIII", chunk[16:32])
            exp_cocoa = struct.unpack("<d", chunk[40:48])[0]
            domain = _cstr(chunk, url_off)
            name = _cstr(chunk, name_off)
            path = _cstr(chunk, path_off) or "/"
            val = _cstr(chunk, val_off)
            if not domain or not name or not _is_x_domain(domain):
                continue
            secure = bool(flags & 1)
            http_only = bool(flags & 4)
            expires = int(exp_cocoa + 978307200) if exp_cocoa > 0 else None
            cookie = http.cookiejar.Cookie(
                version=0,
                name=name,
                value=val,
                port=None,
                port_specified=False,
                domain=domain,
                domain_specified=True,
                domain_initial_dot=domain.startswith("."),
                path=path,
                path_specified=True,
                secure=secure,
                expires=expires,
                discard=expires is None,
                comment=None,
                comment_url=None,
                rest={"HttpOnly": None} if http_only else {},
                rfc2109=False,
            )
            jar.set_cookie(cookie)
    return jar


def _cookie_key(c: http.cookiejar.Cookie) -> Tuple[str, str, str]:
    return (c.domain.lower(), c.path, c.name)


def load_and_merge_cookies() -> http.cookiejar.MozillaCookieJar:
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    try:
        os.chmod(STATE_DIR, 0o700)
    except OSError:
        pass

    merged = http.cookiejar.MozillaCookieJar(str(COOKIE_JAR_PATH))
    existing_map: Dict[Tuple[str, str, str], http.cookiejar.Cookie] = {}
    if COOKIE_JAR_PATH.exists():
        try:
            merged.load(str(COOKIE_JAR_PATH), ignore_discard=True, ignore_expires=True)
            for c in merged:
                if _is_x_domain(c.domain):
                    existing_map[_cookie_key(c)] = c
        except Exception:
            existing_map = {}

    safari_jar = _extract_safari_cookies_to_jar()
    safari_auth: Dict[str, str] = {}
    for c in safari_jar:
        if c.name in ("auth_token", "twid") and c.value:
            safari_auth[c.name] = c.value

    account_switched = False
    for k, old in existing_map.items():
        if k[2] in safari_auth and safari_auth[k[2]] != old.value:
            account_switched = True
            break

    final_jar = http.cookiejar.MozillaCookieJar(str(COOKIE_JAR_PATH))
    if not account_switched:
        for c in existing_map.values():
            final_jar.set_cookie(c)

    for c in safari_jar:
        k = _cookie_key(c)
        prev = existing_map.get(k) if not account_switched else None
        if prev is None:
            final_jar.set_cookie(c)
            continue
        c_exp = c.expires or 0
        p_exp = prev.expires or 0
        if c.name in ("auth_token", "twid", "kdt"):
            if c.value and (c_exp >= p_exp or not prev.value):
                final_jar.set_cookie(c)
        elif c_exp > p_exp or not prev.value:
            final_jar.set_cookie(c)

    final_jar.save(str(COOKIE_JAR_PATH), ignore_discard=True, ignore_expires=True)
    _ensure_private_file(COOKIE_JAR_PATH)
    return final_jar


def _get_cookie_value(jar: http.cookiejar.CookieJar, name: str) -> Optional[str]:
    for c in jar:
        if c.name == name and _is_x_domain(c.domain) and c.value:
            if c.domain.lstrip(".").lower().endswith("x.com"):
                return c.value
    for c in jar:
        if c.name == name and _is_x_domain(c.domain) and c.value:
            return c.value
    return None


def _extract_user_id(jar: http.cookiejar.CookieJar) -> Optional[str]:
    twid = _get_cookie_value(jar, "twid")
    if not twid:
        return None
    m = re.search(r"u(?:=|%3D)(\d+)", twid)
    return m.group(1) if m else None


def _x_headers(jar: http.cookiejar.CookieJar, extra: Optional[Dict[str, str]] = None) -> Dict[str, str]:
    headers = {
        "User-Agent": USER_AGENT,
        "Authorization": X_BEARER,
        "Accept": "*/*",
        "Accept-Language": "en-US,en;q=0.9",
        "Referer": "https://x.com/",
        "x-twitter-active-user": "yes",
        "x-twitter-auth-type": "OAuth2Session",
        "x-twitter-client-language": "en",
    }
    ct0 = _get_cookie_value(jar, "ct0")
    if ct0:
        headers["x-csrf-token"] = ct0
    if extra:
        headers.update(extra)
    return headers


def refresh_session(jar: http.cookiejar.MozillaCookieJar) -> Tuple[bool, Optional[str]]:
    auth_token = _get_cookie_value(jar, "auth_token")
    ct0 = _get_cookie_value(jar, "ct0")
    user_id = _extract_user_id(jar)
    if not auth_token or not ct0 or not user_id:
        return False, None

    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
    for endpoint in (
        "https://x.com/i/api/1.1/account/settings.json",
        "https://x.com/home",
    ):
        req = urllib.request.Request(endpoint, headers=_x_headers(jar))
        try:
            with opener.open(req, timeout=20) as resp:
                _ = resp.read(4096)
                if 200 <= resp.status < 300:
                    jar.save(str(COOKIE_JAR_PATH), ignore_discard=True, ignore_expires=True)
                    _ensure_private_file(COOKIE_JAR_PATH)
                    return True, _extract_user_id(jar)
        except urllib.error.HTTPError as exc:
            if exc.code in (401, 403):
                continue
        except Exception:
            continue

    jar.save(str(COOKIE_JAR_PATH), ignore_discard=True, ignore_expires=True)
    _ensure_private_file(COOKIE_JAR_PATH)
    return bool(_get_cookie_value(jar, "auth_token") and _get_cookie_value(jar, "ct0")), user_id


def discover_likes_graphql(opener: urllib.request.OpenerDirector, jar: http.cookiejar.CookieJar) -> Tuple[str, Dict[str, Any]]:
    features = dict(DEFAULT_LIKES_FEATURES)
    try:
        req = urllib.request.Request("https://x.com/home", headers={"User-Agent": USER_AGENT})
        with opener.open(req, timeout=20) as resp:
            html = resp.read(1_000_000).decode("utf-8", errors="ignore")
        m_js = MAIN_JS_RE.search(html)
        if m_js:
            js_req = urllib.request.Request(m_js.group(0), headers={"User-Agent": USER_AGENT})
            with opener.open(js_req, timeout=25) as js_resp:
                js_text = js_resp.read(8_000_000).decode("utf-8", errors="ignore")
            m_gql = LIKES_GQL_RE.search(js_text)
            if m_gql:
                qid = m_gql.group(1)
                sw_raw = m_gql.group(2) or ""
                for sw in re.findall(r'"([^"]+)"', sw_raw):
                    features.setdefault(sw, True)
                return qid, features
    except Exception:
        pass
    return DEFAULT_LIKES_QUERY_ID, features


def load_archive() -> Set[str]:
    archived: Set[str] = set()
    if ARCHIVE_PATH.exists():
        try:
            for line in ARCHIVE_PATH.read_text(encoding="utf-8", errors="ignore").splitlines():
                parts = line.strip().split()
                if len(parts) >= 2:
                    archived.add(parts[-1])
        except OSError:
            pass
    return archived


def append_archive(tweet_id: str, archived: Set[str]) -> None:
    if tweet_id in archived:
        return
    archived.add(tweet_id)
    ARCHIVE_PATH.parent.mkdir(parents=True, exist_ok=True)
    with open(ARCHIVE_PATH, "a", encoding="utf-8") as fh:
        fh.write(f"twitter {tweet_id}\n")
    _ensure_private_file(ARCHIVE_PATH)


def seed_archive_from_target_dir(archived: Set[str]) -> None:
    TARGET_DIR.mkdir(parents=True, exist_ok=True)
    try:
        entries = list(os.scandir(TARGET_DIR))
    except OSError:
        return
    for entry in entries:
        if not entry.is_file():
            continue
        if entry.name.startswith(".") or entry.name.endswith((".part", ".ytdl", ".tmp")):
            continue
        m = ID_IN_FILENAME_RE.search(entry.name)
        if m:
            tid = m.group(1) or m.group(2)
            if tid and tid not in archived:
                append_archive(tid, archived)


def _unwrap_tweet(node: Any) -> Optional[Dict[str, Any]]:
    if not isinstance(node, dict):
        return None
    if node.get("__typename") == "TweetWithVisibilityResults" and isinstance(node.get("tweet"), dict):
        node = node["tweet"]
    if "legacy" in node or "rest_id" in node:
        return node
    return None


def _media_list_from_tweet(tweet: Dict[str, Any]) -> List[Dict[str, Any]]:
    items: List[Dict[str, Any]] = []
    legacy = tweet.get("legacy") if isinstance(tweet.get("legacy"), dict) else {}
    for container in (
        legacy.get("extended_entities", {}),
        legacy.get("entities", {}),
    ):
        if isinstance(container, dict) and isinstance(container.get("media"), list):
            items.extend([m for m in container["media"] if isinstance(m, dict)])
    rt = _unwrap_tweet((tweet.get("legacy", {}) or {}).get("retweeted_status_result", {}).get("result"))
    if rt is None:
        rt = _unwrap_tweet((tweet.get("retweeted_status_result") or {}).get("result"))
    if rt is not None:
        items.extend(_media_list_from_tweet(rt))
    qt = _unwrap_tweet((tweet.get("quoted_status_result") or {}).get("result"))
    if qt is not None:
        items.extend(_media_list_from_tweet(qt))
    return items


def _has_video_media(tweet: Dict[str, Any]) -> Tuple[bool, List[str]]:
    media = _media_list_from_tweet(tweet)
    has_vid = False
    mp4_urls: List[str] = []
    for m in media:
        mtype = m.get("type")
        if mtype in ("video", "animated_gif") or isinstance(m.get("video_info"), dict):
            has_vid = True
            variants = (m.get("video_info") or {}).get("variants") or []
            best_url = None
            best_br = -1
            for v in variants:
                if not isinstance(v, dict):
                    continue
                if v.get("content_type") == "video/mp4" and isinstance(v.get("url"), str):
                    br = int(v.get("bitrate") or 0)
                    if br > best_br:
                        best_br = br
                        best_url = v["url"]
            if best_url and best_url not in mp4_urls:
                mp4_urls.append(best_url)
    card = tweet.get("card")
    if isinstance(card, dict) and not has_vid:
        card_str = json.dumps(card)
        if '"player_url"' in card_str or '"amplify_card"' in card_str or '"video_website"' in card_str:
            has_vid = True
    return has_vid, mp4_urls


def _extract_timeline_entries(payload: Dict[str, Any]) -> Tuple[List[Dict[str, Any]], Optional[str]]:
    tweets: List[Dict[str, Any]] = []
    bottom_cursor: Optional[str] = None

    def walk(obj: Any) -> None:
        nonlocal bottom_cursor
        if isinstance(obj, dict):
            if obj.get("cursorType") == "Bottom" and isinstance(obj.get("value"), str):
                bottom_cursor = obj["value"]
            if "tweet_results" in obj and isinstance(obj["tweet_results"], dict):
                tw = _unwrap_tweet(obj["tweet_results"].get("result"))
                if tw is not None:
                    tweets.append(tw)
                return
            for v in obj.values():
                walk(v)
        elif isinstance(obj, list):
            for it in obj:
                walk(it)

    walk(payload)
    return tweets, bottom_cursor


def _download_with_ytdlp(tweet_id: str) -> bool:
    if not YT_DLP_PATH.exists():
        return False
    cmd = [
        str(YT_DLP_PATH),
        "--cookies",
        str(COOKIE_JAR_PATH),
        "--impersonate",
        "chrome",
        "--no-playlist",
        "--no-overwrites",
        "--merge-output-format",
        "mp4",
        "-f",
        "bv*[vcodec^=avc1]+ba[acodec^=mp4a]/bv*+ba/b",
        "-S",
        "res:1080,vcodec:h264,acodec:aac,ext:mp4:m4a",
        "-P",
        str(TARGET_DIR),
        "-o",
        "%(title).120B [%(id)s].%(ext)s",
        "--quiet",
        "--no-warnings",
        "--",
        f"https://x.com/i/status/{tweet_id}",
    ]
    if FFMPEG_DIR.exists():
        cmd[1:1] = ["--ffmpeg-location", str(FFMPEG_DIR)]
    try:
        proc = subprocess.run(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=600,
        )
        return proc.returncode == 0
    except Exception:
        return False


def _download_mp4_variants_direct(
    tweet_id: str, urls: List[str], opener: urllib.request.OpenerDirector
) -> Tuple[bool, bool]:
    """Download direct MP4 variants; report (ok_any, permanent_unavailable)."""
    if not urls:
        return False, False
    ok_any = False
    attempted = 0
    permanent_failures = 0
    for idx, media_url in enumerate(urls, start=1):
        suffix = "" if len(urls) == 1 else f"-{idx}"
        dest = TARGET_DIR / f"x-video [{tweet_id}]{suffix}.mp4"
        if dest.exists():
            ok_any = True
            continue
        attempted += 1
        tmp = TARGET_DIR / f".tmp-{tweet_id}{suffix}.mp4.part"
        req = urllib.request.Request(media_url, headers={"User-Agent": USER_AGENT})
        try:
            with opener.open(req, timeout=180) as resp, open(tmp, "wb") as out:
                while True:
                    chunk = resp.read(65536)
                    if not chunk:
                        break
                    out.write(chunk)
            os.replace(tmp, dest)
            ok_any = True
        except urllib.error.HTTPError as exc:
            if exc.code in (403, 404, 410):
                permanent_failures += 1
        except Exception:
            pass
        finally:
            try:
                tmp.unlink(missing_ok=True)
            except OSError:
                pass
    permanent_unavailable = (
        not ok_any
        and bool(urls)
        and attempted > 0
        and permanent_failures == attempted
    )
    return ok_any, permanent_unavailable


def write_anonymous_state(status: str, pages: int, scanned: int, downloaded: int, skipped: int, errors: int) -> None:
    payload = {
        "last_run_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "status": status,
        "pages": pages,
        "scanned": scanned,
        "downloaded": downloaded,
        "skipped": skipped,
        "errors": errors,
    }
    tmp = STATE_JSON_PATH.with_suffix(".tmp")
    tmp.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    _ensure_private_file(tmp)
    os.replace(tmp, STATE_JSON_PATH)
    _ensure_private_file(STATE_JSON_PATH)


def main() -> int:
    parser = argparse.ArgumentParser(description="Sync liked X video posts using mini Safari session.")
    parser.add_argument("--verify-only", action="store_true", help="Verify Safari X cookies & destination only.")
    args = parser.parse_args()

    TARGET_DIR.mkdir(parents=True, exist_ok=True)
    jar = load_and_merge_cookies()
    session_ok, user_id = refresh_session(jar)

    if args.verify_only:
        has_auth = bool(_get_cookie_value(jar, "auth_token"))
        has_ct0 = bool(_get_cookie_value(jar, "ct0"))
        has_uid = bool(user_id)
        dir_ok = TARGET_DIR.is_dir() and os.access(TARGET_DIR, os.W_OK)
        if has_auth and has_ct0 and has_uid and dir_ok:
            print(f"ok: session_cookies=valid keepalive={str(session_ok).lower()} target_dir=ready")
            return 0
        print(
            f"error: session_cookies=missing auth={str(has_auth).lower()} "
            f"ct0={str(has_ct0).lower()} twid={str(has_uid).lower()} target_dir_ok={str(dir_ok).lower()}"
        )
        return 2

    if not session_ok or not user_id:
        write_anonymous_state("session_invalid", 0, 0, 0, 0, 1)
        print("x-likes-sync: session=invalid_or_logged_out pages=0 scanned=0 downloaded=0 skipped=0 errors=1")
        return 2

    archived = load_archive()
    seed_archive_from_target_dir(archived)

    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
    query_id, features = discover_likes_graphql(opener, jar)
    seen_in_run: Set[str] = set()
    cursor: Optional[str] = None
    seen_cursors: Set[str] = set()

    pages = 0
    scanned = 0
    downloaded = 0
    skipped = 0
    errors = 0

    for _ in range(500):
        variables: Dict[str, Any] = {
            "userId": user_id,
            "count": 100,
            "includePromotedContent": False,
            "withClientEventToken": False,
            "withBirdwatchNotes": False,
            "withVoice": True,
            "withV2Timeline": True,
        }
        if cursor:
            variables["cursor"] = cursor
        qs = urllib.parse.urlencode(
            {
                "variables": json.dumps(variables, separators=(",", ":")),
                "features": json.dumps(features, separators=(",", ":")),
            }
        )
        gql_url = f"https://x.com/i/api/graphql/{query_id}/Likes?{qs}"
        req = urllib.request.Request(gql_url, headers=_x_headers(jar))
        payload: Optional[Dict[str, Any]] = None
        try:
            with opener.open(req, timeout=25) as resp:
                payload = json.loads(resp.read().decode("utf-8", errors="ignore"))
        except urllib.error.HTTPError as exc:
            if exc.code == 404 and query_id != DEFAULT_LIKES_QUERY_ID:
                query_id = DEFAULT_LIKES_QUERY_ID
                continue
            errors += 1
            break
        except Exception:
            errors += 1
            break

        if not isinstance(payload, dict):
            break
        pages += 1
        tweets, next_cursor = _extract_timeline_entries(payload)
        new_tweets_on_page = 0

        for tw in tweets:
            legacy = tw.get("legacy") if isinstance(tw.get("legacy"), dict) else {}
            tid = str(tw.get("rest_id") or legacy.get("id_str") or "").strip()
            if not tid or tid in seen_in_run:
                continue
            seen_in_run.add(tid)
            new_tweets_on_page += 1
            scanned += 1

            if tid in archived:
                skipped += 1
                continue

            has_vid, mp4_urls = _has_video_media(tw)
            if not has_vid:
                append_archive(tid, archived)
                skipped += 1
                continue

            if _download_with_ytdlp(tid):
                append_archive(tid, archived)
                downloaded += 1
            else:
                ok_direct, perm_unavail = _download_mp4_variants_direct(tid, mp4_urls, opener)
                if ok_direct:
                    append_archive(tid, archived)
                    downloaded += 1
                elif perm_unavail:
                    append_archive(tid, archived)
                    skipped += 1
                else:
                    errors += 1

        if not next_cursor or next_cursor in seen_cursors or new_tweets_on_page == 0:
            break
        seen_cursors.add(next_cursor)
        cursor = next_cursor
        time.sleep(0.4)

    jar.save(str(COOKIE_JAR_PATH), ignore_discard=True, ignore_expires=True)
    _ensure_private_file(COOKIE_JAR_PATH)
    write_anonymous_state("ok" if errors == 0 else "partial_error", pages, scanned, downloaded, skipped, errors)
    print(f"x-likes-sync: session=ok pages={pages} scanned={scanned} downloaded={downloaded} skipped={skipped} errors={errors}")
    return 0 if errors == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
