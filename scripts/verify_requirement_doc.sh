#!/bin/bash
set -euo pipefail

# Self-installation mode for .git/hooks/pre-commit
if [ "${1:-}" = "--install" ]; then
    ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
    HOOK_DIR="$(git rev-parse --git-path hooks 2>/dev/null || echo "$ROOT/.git/hooks")"
    mkdir -p "$HOOK_DIR"
    HOOK_FILE="$HOOK_DIR/pre-commit"
    cat << 'EOF' > "$HOOK_FILE"
#!/bin/bash
set -euo pipefail
ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
if [ -f "$ROOT/scripts/verify_engineering_doc_lang.sh" ]; then
    "$ROOT/scripts/verify_engineering_doc_lang.sh"
fi
if [ -f "$ROOT/scripts/verify_requirement_doc.sh" ]; then
    "$ROOT/scripts/verify_requirement_doc.sh"
fi
exit 0
EOF
    chmod +x "$HOOK_FILE"
    echo "Installed pre-commit hook to $HOOK_FILE"
    exit 0
fi

ROOT="${CUESEEKER_REPO_ROOT:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"

exec python3 - "$ROOT" "$@" << 'PYEOF'
import os
import re
import subprocess
import sys
from datetime import date

FILENAME_RE = re.compile(
    r"^(20[0-9]{2})(0[1-9]|1[0-2])(0[1-9]|[12][0-9]|3[01])"
    r"-(Feature|Bug|UI|Performance|Engineering|Docs)"
    r"-([A-Za-z0-9]+(?:[ -][A-Za-z0-9]+)*)\.md$"
)

EXPECTED_H1 = [
    "# 版本",
    "# 关联设计",
    "# 需求描述",
    "# 验收标准",
]

FENCE_OPEN_RE = re.compile(r"^[ \t]*(`{3,}|~{3,})")
H1_RE = re.compile(r"^#[ \t]+(.+?)[ \t]*$")

DESIGN_PATH_RE = re.compile(r"(?:/)?(docs/human/design/[^`\n\"'()<>]+?\.md)")
OTHER_DOCS_PATH_RE = re.compile(
    r"(?:/)?(docs/(?!human/design/|human/requirements/\))[A-Za-z0-9_./ -]+?\.md)"
)
EXPLICIT_NONE_RE = re.compile(r"^[ \t]*(?:[-*][ \t]+)?(?:无|None)\b", re.MULTILINE)

FORBIDDEN_RULES = [
    (
        "machine-local path",
        re.compile(r"(?:/Users/|/Volumes/|/private/var/|file://|~/(?=[A-Za-z0-9_.-])|\$HOME\b)"),
    ),
    (
        "build, test, or Git CLI command",
        re.compile(
            r"\b(?:swift[ \t]+(?:build|test|run)|xcodebuild|cargo[ \t]+(?:build|test|check)"
            r"|git[ \t]+(?:add|commit|push|status|diff|log|checkout|switch|reset|rm)"
            r"|(?:bash|sh)[ \t]+scripts/|\./scripts/)\b"
        ),
    ),
    (
        "engineering documentation or agent config path",
        re.compile(r"(?:docs/engineering/|(?<![A-Za-z0-9_-])(?:GEMINI|AGENTS|CLAUDE)\.md\b)"),
    ),
    (
        "application source directory or code file suffix",
        re.compile(
            r"(?:apps/macos-native\b|(?<![A-Za-z0-9_-])Package\.swift\b"
            r"|(?<![A-Za-z0-9_/-])Sources/[A-Za-z0-9_]"
            r"|(?<![A-Za-z0-9_/-])Tests/[A-Za-z0-9_]"
            r"|(?:[A-Za-z0-9_+-]+|(?<=[\s`'\"(]))\.(?:[sS]wift|rs|hpp|cpp|mm|sh|py)\b"
            r"|[A-Za-z0-9_+-]{2,}\.(?:h|c|cc|m)\b"
            r"|(?<=[\s`'\"(])\.(?:h|c|cc|m)\b)"
        ),
    ),
]


def check_filename(rel_or_display_path: str, is_staged: bool):
    errors = []
    norm = rel_or_display_path.replace("\\", "/")
    if is_staged:
        parent = os.path.dirname(norm)
        if parent != "docs/human/requirements":
            errors.append(
                f"Requirement file must live directly under 'docs/human/requirements/', not '{norm}'."
            )
            return errors
    bn = os.path.basename(norm)
    if any(ord(ch) < 32 or ord(ch) > 126 for ch in bn):
        errors.append(
            f"Filename '{bn}' must use printable ASCII characters only."
        )
        return errors
    m = FILENAME_RE.match(bn)
    if not m:
        errors.append(
            f"Filename '{bn}' must match 'YYYYMMDD-<Category>-<English Title>.md' "
            f"(Category: Feature | Bug | UI | Performance | Engineering | Docs; "
            f"Title: ASCII letters, digits, single spaces, or hyphens)."
        )
        return errors
    year, month, day = int(m.group(1)), int(m.group(2)), int(m.group(3))
    try:
        date(year, month, day)
    except ValueError:
        errors.append(f"Filename '{bn}' has an invalid calendar date '{year:04d}{month:02d}{day:02d}'.")
    title = m.group(5)
    if not re.search(r"[A-Za-z]{2,}", title):
        errors.append(f"Filename '{bn}' must contain a meaningful English title.")
    return errors


def parse_sections(text: str):
    errors = []
    lines = text.splitlines()
    in_fence = None
    h1_positions = []

    for idx, raw_line in enumerate(lines):
        fence_match = FENCE_OPEN_RE.match(raw_line)
        if fence_match:
            marker = fence_match.group(1)
            if in_fence is None:
                in_fence = (marker[0], len(marker))
                continue
            if (
                marker[0] == in_fence[0]
                and len(marker) >= in_fence[1]
                and raw_line[fence_match.end():].strip() == ""
            ):
                in_fence = None
                continue
        if in_fence is not None:
            continue

        if raw_line.startswith("#") and not raw_line.startswith("##"):
            m = H1_RE.match(raw_line)
            heading = f"# {m.group(1)}" if m else raw_line.strip()
            h1_positions.append((idx, heading))

    if in_fence is not None:
        errors.append("Unclosed fenced code block detected.")

    found_headings = [h for _, h in h1_positions]
    if found_headings != EXPECTED_H1:
        errors.append(
            f"Top-level headings must be in exact order {EXPECTED_H1}; found {found_headings}."
        )
        return errors, {}

    first_h1_idx = h1_positions[0][0]
    leading_text = "\n".join(lines[:first_h1_idx]).strip()
    if leading_text:
        errors.append("Content before '# 版本' is forbidden.")

    sections = {}
    for i, (start_idx, heading) in enumerate(h1_positions):
        end_idx = h1_positions[i + 1][0] if i + 1 < len(h1_positions) else len(lines)
        body = "\n".join(lines[start_idx + 1 : end_idx]).strip()
        if not body:
            errors.append(f"Section '{heading}' must not be empty.")
        sections[heading] = body

    return errors, sections


def design_path_exists(repo_root: str, rel_design_path: str) -> bool:
    full_path = os.path.join(repo_root, rel_design_path)
    if os.path.isfile(full_path):
        return True
    proc = subprocess.run(
        ["git", "-C", repo_root, "cat-file", "-e", f":{rel_design_path}"],
        capture_output=True,
    )
    return proc.returncode == 0


def check_related_design(repo_root: str, section_body: str):
    errors = []
    for bad_m in OTHER_DOCS_PATH_RE.finditer(section_body):
        bad_path = bad_m.group(1).strip()
        if not bad_path.startswith("docs/human/design/"):
            errors.append(
                f"'# 关联设计' must reference files under 'docs/human/design/' only (found '{bad_path}')."
            )

    design_paths = [m.group(1).strip() for m in DESIGN_PATH_RE.finditer(section_body)]
    if design_paths:
        seen = set()
        for rel_p in design_paths:
            if rel_p in seen:
                continue
            seen.add(rel_p)
            if not design_path_exists(repo_root, rel_p):
                errors.append(
                    f"Referenced design document does not exist in repository: '{rel_p}'."
                )
    else:
        if not EXPLICIT_NONE_RE.search(section_body):
            errors.append(
                "'# 关联设计' must either cite existing 'docs/human/design/...md' path(s) "
                "or explicitly state '无' / 'None'."
            )
    return errors


def check_forbidden_content(text: str):
    errors = []
    for line_no, raw_line in enumerate(text.splitlines(), 1):
        for label, pattern in FORBIDDEN_RULES:
            m = pattern.search(raw_line)
            if m:
                errors.append(
                    f"Line {line_no}: forbidden {label} '{m.group(0)}' in: {raw_line.strip()}"
                )
    return errors


def load_targets(repo_root: str, cli_files):
    targets = []
    if cli_files:
        for file_arg in cli_files:
            if not os.path.isfile(file_arg):
                sys.stderr.write(f"error: requirement file does not exist: '{file_arg}'\n")
                sys.exit(1)
            with open(file_arg, "r", encoding="utf-8") as fh:
                targets.append((file_arg, fh.read(), False))
        return targets

    proc = subprocess.run(
        ["git", "-C", repo_root, "diff", "--cached", "--name-only", "-z", "--diff-filter=ACMR"],
        capture_output=True,
        check=True,
    )
    staged_paths = [p.decode("utf-8") for p in proc.stdout.split(b"\0") if p]
    for rel_path in staged_paths:
        if not rel_path.startswith("docs/human/requirements/"):
            continue
        blob = subprocess.run(
            ["git", "-C", repo_root, "show", f":{rel_path}"],
            capture_output=True,
            check=True,
        )
        targets.append((rel_path, blob.stdout.decode("utf-8"), True))
    return targets


def main():
    repo_root = sys.argv[1]
    cli_files = sys.argv[2:]
    targets = load_targets(repo_root, cli_files)

    all_failures = []
    for display_path, content, is_staged in targets:
        file_errors = []
        file_errors.extend(check_filename(display_path, is_staged))
        sec_errors, sections = parse_sections(content)
        file_errors.extend(sec_errors)
        if "# 关联设计" in sections:
            file_errors.extend(check_related_design(repo_root, sections["# 关联设计"]))
        file_errors.extend(check_forbidden_content(content))
        if file_errors:
            all_failures.append((display_path, file_errors))

    if not all_failures:
        sys.exit(0)

    sys.stderr.write("=" * 80 + "\n")
    sys.stderr.write("Requirement Document Verification Failed:\n")
    for display_path, file_errors in all_failures:
        sys.stderr.write(f"  File: {display_path}\n")
        for err in file_errors[:12]:
            sys.stderr.write(f"    - {err}\n")
        remaining = len(file_errors) - 12
        if remaining > 0:
            sys.stderr.write(f"    - ... and {remaining} more issue(s)\n")
    sys.stderr.write("=" * 80 + "\n")
    sys.exit(1)


if __name__ == "__main__":
    main()
PYEOF
