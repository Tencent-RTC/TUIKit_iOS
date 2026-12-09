#!/usr/bin/env python3
"""TCGiftPlayerKit 发布脚本：external pod + SwiftPM 两条通道，共用一个 xcframework zip。

本产品走二进制分发：
  - zip 由 ../TCGiftPlayerKit/Packaging/build_xcframework.sh 产出，本脚本不编译、不重新打包，
    否则 checksum 会变；可用 --artifact 指定实际产物路径。
  - podspec 用 vendored_frameworks，壳仓库 Package.swift 用 binaryTarget(url:checksum:)。
  - 两条通道都依赖 COS 上同一个 zip：pod 通道靠它下载，spm 通道靠它解析 binaryTarget。

产品信息全部在 TCGiftPlayerKit/ 配置目录里，改依赖、平台、产物命名都不要改本脚本：
  TCGiftPlayerKit/release.json          产品参数、命名规则、模板变量
  TCGiftPlayerKit/podspec.tpl           对外 podspec（原生 Ruby）
  TCGiftPlayerKit/Package.swift.tpl     壳仓库清单（原生 Swift）

模板里 {{VERSION}} / {{SHA256}} / {{ZIP_URL}} 由脚本运行时注入，
其余 {{XXX}} 从 release.json 的 template_vars 或 --var 取。


依赖：python3 标准库、coscli、git、curl。
凭据只从环境变量读：GITHUB_TOKEN 经 GIT_CONFIG_* 传给 git 子进程，不进命令行、
不写 .git/config、不进日志；COS 凭证写 0600 临时文件，用完即删。

用法（蓝盾页面上的 Shell 步骤，先跑构建脚本产出 zip）：
  python3 release_tcgiftplayerkit.py --version "${GIFT_VERSION}" \
      --spm-repo "${GIFT_SPM_REPO_URL}"
  --channel pod / --channel spm 只发一条通道；--dry-run 只本地产出，不触网、不写入远端。
"""
import argparse
import base64
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_CONFIG = os.path.join(HERE, "TCGiftPlayerKit")
PLACEHOLDER = re.compile(r"\{\{(\w+)\}\}")
VERSION_RE = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")


def fail(msg):
    raise SystemExit("ERROR: %s" % msg)


def mask(text):
    """日志统一脱敏：任何凭据出现都替换掉。"""
    for secret in (os.environ.get("GITHUB_TOKEN", ""),
                   os.environ.get("COS_SECRET_ID", ""),
                   os.environ.get("COS_SECRET_KEY", "")):
        if secret:
            text = text.replace(secret, "***")
    return text


def run(cmd, cwd=None, env=None):
    r = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, text=True)
    if r.returncode != 0:
        fail("命令失败: %s\n%s\n%s" % (
            mask(" ".join(str(a) for a in cmd)),
            mask(r.stdout or ""), mask(r.stderr or "")))
    return r.stdout or ""


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def verify_artifact_zip(path, checksum):
    """确认构建产物可用，且构建脚本记录的 checksum 与实际 zip 一致。"""
    if not os.path.isfile(path):
        fail("找不到构建产物 zip：%s\n先执行 ../TCGiftPlayerKit/Packaging/build_xcframework.sh，"
             "或用 --artifact 指定实际路径。" % path)
    names = []
    try:
        with zipfile.ZipFile(path) as z:
            names = z.namelist()
    except zipfile.BadZipFile:
        fail("构建产物不是有效 zip：%s" % path)
    tops = {n.split("/", 1)[0] for n in names if "/" in n}
    if not any(t.endswith(".xcframework") for t in tops):
        fail("zip 顶层没有 .xcframework 目录，SwiftPM binaryTarget 无法使用：%s" % path)
    sidecar = path + ".checksum.txt"
    if os.path.isfile(sidecar):
        with open(sidecar, encoding="utf-8") as f:
            recorded = f.read().strip().split()
        if recorded and recorded[0].lower() != checksum.lower():
            fail("构建脚本记录的 checksum 与 zip 实际内容不一致：%s vs %s（%s）"
                 % (recorded[0], checksum, sidecar))
    return len(names)


# ---------------------------------------------------------------- 发布前扫描
SECRET_WORD = re.compile(
    r"secret|passwd|password|token|apikey|appkey|privatekey|sdkappid|appid|usersig|userkey",
    re.IGNORECASE)
NOT_SECRET = re.compile(r"^(?:0+|x+|\*+)$|your|example|placeholder|changeme|dummy|<[^>]*>|\{\{",
                        re.IGNORECASE)
OPAQUE = re.compile(r"^[A-Za-z0-9+/=_\-]{16,}$")
DIGITS = re.compile(r"^[0-9]{8,}$")
ASSIGN = re.compile(
    r"(?:let|var|const|static\s+let|public\s+let|private\s+let|fileprivate\s+let)?\s*"
    r"[\"']?([A-Za-z_][A-Za-z0-9_]*)[\"']?\s*"
    r"(?::\s*[A-Za-z_][A-Za-z0-9_<>\[\]?!.,\s]{0,40}?)?[=:]\s*"
    r"(@?\"([^\"\n]+)\"|\d{8,})")
SCAN_EXTS = {".swift", ".m", ".h", ".mm", ".c", ".cc", ".cpp", ".pbxproj",
             ".plist", ".xcconfig", ".json", ".strings", ".metal", ".xcstrings"}


def scan_secrets(root):
    """报「名字像密钥 + 右侧是够长字面量」，覆盖壳仓库里可能残留的文本文件。"""
    hits = []
    for base, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d not in (".build", ".swiftpm", "Pods", ".git")]
        for name in files:
            if not name.endswith(tuple(SCAN_EXTS)):
                continue
            path = os.path.join(base, name)
            with open(path, encoding="utf-8", errors="ignore") as f:
                for lineno, line in enumerate(f, 1):
                    if line.strip().startswith(("//", "*", "/*", "#")):
                        continue
                    m = ASSIGN.search(line)
                    if not m or not SECRET_WORD.search(m.group(1)):
                        continue
                    value = m.group(3) or m.group(2).strip('"').strip("'")
                    if NOT_SECRET.search(value):
                        continue
                    opaque = bool(OPAQUE.match(value) and re.search(r"\d", value))
                    numeric_id = bool(DIGITS.match(value) and re.search(
                        r"appid|appkey|apikey|secret|usersig", m.group(1), re.IGNORECASE))
                    if opaque or numeric_id:
                        hits.append("%s:%d: %s" % (os.path.relpath(path, root), lineno, m.group(1)))
    if hits:
        fail("发布前发现疑似硬编码密钥，先修源码再发：\n  " + "\n  ".join(hits))


# ---------------------------------------------------------------- 配置与模板
def load_config(config_dir):
    path = os.path.join(config_dir, "release.json")
    if not os.path.isfile(path):
        fail("配置不存在：%s" % path)
    with open(path, encoding="utf-8") as f:
        cfg = json.load(f)
    for key in ("product", "artifact_zip", "zip_name", "podspec_name"):
        if not cfg.get(key):
            fail("release.json 缺少 %s" % key)
    cfg.setdefault("cos_prefix", "app/tuikit/download/release")
    cfg.setdefault("latest_podspec_key", "")
    cfg.setdefault("branch", "main")
    cfg.setdefault("spm_repo", "")
    cfg.setdefault("template_vars", {})
    cfg.setdefault("spm_dep_targets", [])
    cfg.setdefault("base_url", "")
    for name in ("podspec.tpl", "Package.swift.tpl"):
        if not os.path.isfile(os.path.join(config_dir, name)):
            fail("配置目录缺少模板：%s" % name)
    return cfg


def read_template(config_dir, name):
    with open(os.path.join(config_dir, name), encoding="utf-8") as f:
        return f.read()


def render(text, variables, label):
    def repl(m):
        key = m.group(1)
        if key not in variables:
            fail("模板 %s 里有未提供的占位符 {{%s}}；在 release.json 的 template_vars 或 --var 里补上" % (label, key))
        return str(variables[key])
    out = PLACEHOLDER.sub(repl, text)
    if "{{" in out or "}}" in out:
        fail("模板 %s 渲染后仍有占位符残留" % label)
    return out


# ---------------------------------------------------------------- COS / Git
def write_cos_config(path, sid, key, bucket, region):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        f.write("""cos:
  base:
    secretid: "%s"
    secretkey: "%s"
    sessiontoken: ""
    protocol: "https"
    mode: "SecretKey"
  buckets:
    - name: "%s"
      alias: "%s"
      region: "%s"
      endpoint: "cos.%s.myqcloud.com"
""" % (sid, key, bucket, bucket, region, region))


def cos_upload(local, bucket, key, cfg_path):
    run(["coscli", "cp", local, "cos://%s/%s" % (bucket, key), "-c", cfg_path, "--init-skip"])


def http_status(url):
    r = subprocess.run(["curl", "-s", "-o", os.devnull, "-w", "%{http_code}",
                        "-I", "--max-time", "60", url], capture_output=True, text=True)
    return r.stdout.strip() or "000"


def remote_exists(url):
    return http_status(url) == "200"


def http_get(url):
    r = subprocess.run(["curl", "-s", "--max-time", "60", url],
                       capture_output=True, text=True)
    return r.stdout


def version_tuple(v):
    """三段版本号转整数元组，避免字符串比较把 5.10.0 判成小于 5.9.0。"""
    return tuple(int(part) for part in v.split("."))


def latest_current_version(url):
    """读取 latest 别名 podspec 里的 s.version；404 返回 None（尚未发布过）。"""
    code = http_status(url)
    if code == "404":
        return None
    if code != "200":
        fail("检查 latest 别名状态异常（HTTP %s），无法判断当前版本：%s" % (code, url))
    m = re.search(r"""\bs\.version\s*=\s*['"]([^'"]+)['"]""", http_get(url))
    current = m.group(1) if m else ""
    if not VERSION_RE.match(current):
        fail("latest 别名内容异常，读不到三段版本号：%s" % url)
    return current


def require_absent(targets):
    """发布前确认 COS 目标对象不存在，防止覆盖已发布版本。"""
    for label, url in targets:
        code = http_status(url)
        if code == "200":
            fail("COS 上已有 %s（%s），该版本可能已发布；升版本号重发，不要覆盖" % (label, url))
        if code != "404":
            fail("检查 %s 状态异常（HTTP %s，可能是网络/CDN/权限问题），发布中止：%s"
                 % (label, code, url))


def download_zip(url, dst):
    run(["curl", "-fsSL", "--max-time", "600", "-o", dst, url])


def resolve_zip(url, local_zip, local_sha, work, dry_run):
    """决定本次发布用哪份 zip，并校验远端内容。

    两条通道并行时各自跑 build_xcframework.sh，ditto 带时间戳，两次产物的字节
    通常不同。只判断 HTTP 200 就复用会让 podspec / Package.swift 里的 checksum
    与 COS 上实际 zip 对不上。COS 上已存在的那份是唯一真源：下载后按它的
    sha256 重新渲染，本地产物同步替换。
    """
    if dry_run:
        return "dry-run", local_sha, "local"
    code = http_status(url)
    if code == "404":
        return "upload", local_sha, "local"
    if code != "200":
        fail("检查 zip 状态异常（HTTP %s，可能是网络/CDN/权限问题），发布中止：%s"
             % (code, url))
    tmp = os.path.join(work, "remote.zip")
    download_zip(url, tmp)
    remote_sha = sha256_file(tmp)
    if remote_sha == local_sha:
        print("    zip 已存在且与本地构建产物一致，复用 %s" % url)
        return "reuse", local_sha, "local"
    verify_artifact_zip(tmp, remote_sha)
    shutil.copyfile(tmp, local_zip)
    print("    注意：远端 zip 与本地构建产物不同；以 COS 上已有版本为准，"
          "checksum 改为 %s" % remote_sha)
    return "reuse", remote_sha, "remote"


def verify_remote_zip(url, expected_sha, work):
    """上传或复用之后，确认 COS 上实际可下载的 zip 与本次渲染用的 checksum 一致。"""
    tmp = os.path.join(work, "verify.zip")
    download_zip(url, tmp)
    actual = sha256_file(tmp)
    if actual != expected_sha:
        fail("COS 上的 zip 与本次发布使用的 checksum 不一致（期望 %s，实际 %s）；"
             "可能是并行 Job 覆盖了同名对象。不要继续使用该版本，"
             "核对 %s 后按 result.json 的 pending 处理" % (expected_sha, actual, url))


def git_env(token):
    """token 经环境变量传给 git，不进 argv、不写 .git/config、不进日志。

    GitHub 的 git smart HTTP 端点不接受 Bearer（会返回 invalid credentials），
    必须用 Basic: base64("x-access-token:<token>")，与 GitHub Actions checkout 一致。
    """
    env = os.environ.copy()
    for key in ("GIT_CONFIG_COUNT", "GIT_CONFIG_KEY_0", "GIT_CONFIG_VALUE_0"):
        env.pop(key, None)
    if token:
        basic = base64.b64encode(("x-access-token:%s" % token).encode("utf-8")).decode("ascii")
        env["GIT_CONFIG_COUNT"] = "1"
        env["GIT_CONFIG_KEY_0"] = "http.extraheader"
        env["GIT_CONFIG_VALUE_0"] = "AUTHORIZATION: basic %s" % basic
    return env


def prepare_spm_repo(repo, branch, work, token, version, dry_run):
    """确认壳仓库可达、tag 未占用；任何远端读失败都必须中止，不能静默继续。"""
    dst = os.path.join(work, "spm-repo")
    os.makedirs(dst, exist_ok=True)
    env = git_env(token)
    run(["git", "init", "-q"], dst, env)
    run(["git", "remote", "add", "origin", repo], dst, env)
    if dry_run:
        return dst, env

    heads = run(["git", "ls-remote", "--heads", "origin", branch], dst, env)
    if heads.strip():
        run(["git", "fetch", "-q", "origin",
             "refs/heads/%s:refs/remotes/origin/%s" % (branch, branch)], dst, env)
        run(["git", "fetch", "-q", "origin", "--tags"], dst, env)
        run(["git", "checkout", "-q", "-B", branch,
             "refs/remotes/origin/%s" % branch], dst, env)
    else:
        run(["git", "symbolic-ref", "HEAD", "refs/heads/%s" % branch], dst, env)
        run(["git", "fetch", "-q", "origin", "--tags"], dst, env)
    if run(["git", "tag", "-l", version], dst, env).strip():
        fail("壳仓库已有 tag %s。升版本号重发，不要移动已发布 tag。" % version)
    return dst, env


def write_spm_manifest(dst, package_text, dep_targets):
    """壳仓库：Package.swift 与依赖承载 target 的占位源码，不带 Binaries/。"""
    for name in ("Sources", "Binaries"):
        path = os.path.join(dst, name)
        if os.path.isdir(path):
            shutil.rmtree(path)
    for sub in dep_targets:
        target_dir = os.path.join(dst, "Sources", sub)
        os.makedirs(target_dir)
        with open(os.path.join(target_dir, "Deps.swift"), "w", encoding="utf-8") as f:
            f.write("\n")
    with open(os.path.join(dst, "Package.swift"), "w", encoding="utf-8") as f:
        f.write(package_text)


def push_spm_repo(dst, repo, branch, env, version, dry_run):
    if dry_run:
        print("    dry-run: would push %s and tag %s" % (mask(repo), version))
        return
    run(["git", "add", "-A"], dst, env)
    dirty = subprocess.run(["git", "diff", "--cached", "--quiet"],
                           cwd=dst, env=env).returncode != 0
    commit = ["git", "-c", "user.email=release@local", "-c", "user.name=release", "commit", "-q"]
    if not dirty:
        commit.append("--allow-empty")
    commit += ["-m", "release %s" % version]
    run(commit, dst, env)
    run(["git", "tag", version], dst, env)
    run(["git", "push", "-q", "--atomic", "origin",
         "refs/heads/%s:refs/heads/%s" % (branch, branch),
         "refs/tags/%s:refs/tags/%s" % (version, version)], dst, env)
    print("    pushed %s tag %s" % (mask(repo), version))


def write_result(work, result):
    path = os.path.join(work, "result.json")
    with open(path, "w", encoding="utf-8") as f:
        json.dump(result, f, indent=2, ensure_ascii=False)
    print("    result %s" % path)


def mark_partial(work, result, uploaded, pending):
    result.update({"status": "partial", "uploaded": uploaded, "pending": pending})
    write_result(work, result)
    print("    部分发布：%s" % pending)


# ---------------------------------------------------------------- 主流程
def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--version", required=True, help="三段版本号，如 1.0.1")
    ap.add_argument("--config", default=DEFAULT_CONFIG, help="配置目录")
    ap.add_argument("--artifact", default="", help="覆盖 xcframework zip 路径")
    ap.add_argument("--spm-repo", default=os.environ.get("GIFT_SPM_REPO_URL", ""),
                    help="SwiftPM 壳仓库 URL，覆盖配置里的 spm_repo")
    ap.add_argument("--var", action="append", default=[], metavar="KEY=VALUE",
                    help="覆盖 release.json 的 template_vars，可重复")
    ap.add_argument("--channel", choices=["all", "pod", "spm"], default="all")
    ap.add_argument("--branch", default="", help="覆盖配置里的 branch")
    ap.add_argument("--cos-prefix", default="", help="覆盖配置里的 cos_prefix")
    ap.add_argument("--base-url", default="", help="覆盖写进索引的下载链接前缀")
    ap.add_argument("--work", default=os.path.join(tempfile.gettempdir(), "release-tcgiftplayerkit"))
    ap.add_argument("--skip-latest", action="store_true",
                    help="不更新 release.json 配置的 latest 别名 podspec")
    ap.add_argument("--force-latest", action="store_true",
                    help="允许 latest 别名回退（版本号不高于当前版本时仍覆盖）")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()

    version = args.version
    if not VERSION_RE.match(version):
        fail("版本号必须是三段 ASCII 数字，收到 %s" % version)

    config_dir = os.path.abspath(args.config)
    cfg = load_config(config_dir)
    product = cfg["product"]
    artifact = os.path.abspath(args.artifact) if args.artifact else os.path.abspath(
        os.path.join(HERE, cfg["artifact_zip"]))
    branch = args.branch or cfg["branch"]
    cos_prefix = args.cos_prefix or cfg["cos_prefix"]
    spm_repo = args.spm_repo or cfg["spm_repo"]

    need_pod = args.channel in ("all", "pod")
    need_spm = args.channel in ("all", "spm")
    if need_spm and not spm_repo:
        fail("SwiftPM 通道需要配置 spm_repo 或 --spm-repo（或 GIFT_SPM_REPO_URL）")

    sid = os.environ.get("COS_SECRET_ID", "")
    secret = os.environ.get("COS_SECRET_KEY", "")
    token = os.environ.get("GITHUB_TOKEN", "")
    bucket = cfg.get("cos_bucket", "")
    region = cfg.get("cos_region", "")
    if not bucket or not region:
        fail("release.json 需要 cos_bucket / cos_region")

    # 两条通道都要用到 COS 上的 zip，所以任何通道都要求 COS 凭据与 coscli。
    if not args.dry_run:
        for name, expected, actual in (("COS_BUCKET", bucket, os.environ.get("COS_BUCKET", "")),
                                       ("COS_REGION", region, os.environ.get("COS_REGION", ""))):
            if actual and actual != expected:
                fail("%s=%s 与配置里的 %s 不一致，检查流水线变量" % (name, actual, expected))
        if not sid or not secret:
            fail("缺少环境变量 COS_SECRET_ID / COS_SECRET_KEY")
        if shutil.which("coscli") is None:
            fail("PATH 里没有 coscli")
        if need_spm and not token:
            fail("缺少环境变量 GITHUB_TOKEN")

    if not os.path.isfile(artifact):
        fail("找不到构建产物 zip：%s\n先执行 ../TCGiftPlayerKit/Packaging/build_xcframework.sh，"
             "或用 --artifact 指定实际路径。" % artifact)
    checksum = sha256_file(artifact)
    entries = verify_artifact_zip(artifact, checksum)
    print("%s %s -> %s (%.1f MB, %d entries)  bucket=%s/%s" % (
        product, version, args.channel,
        os.path.getsize(artifact) / 1024 / 1024, entries, bucket, region))
    print("    sha256 %s" % checksum)

    fmt = {"product": product, "version": version}
    zip_name = cfg["zip_name"].format(**fmt)
    spec_name = cfg["podspec_name"].format(**fmt)
    release_dir = ".".join(version.split(".")[:2])
    cos_base = "https://%s.cos.%s.myqcloud.com" % (bucket, region)
    base_url = args.base_url or cfg["base_url"] or ("%s/%s" % (cos_base, cos_prefix))
    zip_key = "%s/%s/%s" % (cos_prefix, release_dir, zip_name)
    spec_key = "%s/%s/%s" % (cos_prefix, release_dir, spec_name)
    zip_url = "%s/%s/%s" % (base_url, release_dir, zip_name)
    spec_url = "%s/%s/%s" % (base_url, release_dir, spec_name)
    latest_key = cfg["latest_podspec_key"]
    latest_url = "%s/%s" % (cos_base, latest_key) if latest_key else ""

    variables = dict(cfg["template_vars"])
    for item in args.var:
        k, sep, v = item.partition("=")
        if not sep or not k or not v:
            fail("--var 格式应为 KEY=VALUE，收到：%s" % item)
        variables[k] = v
    variables.update({"VERSION": version, "ZIP_URL": zip_url, "SHA256": ""})

    work = os.path.abspath(args.work)
    if os.path.isdir(work):
        shutil.rmtree(work)
    os.makedirs(work)
    local_zip = os.path.join(work, zip_name)
    shutil.copyfile(artifact, local_zip)

    # ① 远端前置检查：全部排在任何远端写操作之前
    spm_dst = None
    spm_env = None
    if need_spm:
        spm_dst, spm_env = prepare_spm_repo(spm_repo, branch, work, token,
                                            version, args.dry_run)
    if not args.dry_run and need_pod:
        require_absent([("podspec", spec_url)])

    # zip 是两条通道共用的，先确定最终 checksum 再渲染模板
    zip_action, checksum, zip_source = resolve_zip(
        zip_url, local_zip, checksum, work, args.dry_run)
    variables["SHA256"] = checksum
    print("    本次 checksum %s（来源 %s）" % (checksum, zip_source))

    # ② 渲染模板与壳仓库
    spec_text = render(read_template(config_dir, "podspec.tpl"), variables, "podspec.tpl")
    package_text = render(read_template(config_dir, "Package.swift.tpl"),
                          variables, "Package.swift.tpl")
    spec_path = os.path.join(work, spec_name)
    with open(spec_path, "w", encoding="utf-8") as f:
        f.write(spec_text)
    with open(os.path.join(work, "Package.swift"), "w", encoding="utf-8") as f:
        f.write(package_text)
    if need_spm:
        write_spm_manifest(spm_dst, package_text, cfg["spm_dep_targets"])
        scan_secrets(spm_dst)

    source_commit = ""
    try:
        source_commit = subprocess.run(
            ["git", "-C", os.path.join(HERE, "..", "TCGiftPlayerKit"), "rev-parse", "HEAD"],
            capture_output=True, text=True).stdout.strip()
    except OSError:
        pass
    result = {
        "status": "dry-run" if args.dry_run else "pending",
        "product": product,
        "version": version,
        "checksum": checksum,
        "channel": args.channel,
        "branch": branch,
        "source_commit": source_commit,
        "cos_bucket": bucket,
        "cos_region": region,
        "artifact_zip": os.path.basename(artifact),
        "zip_name": zip_name,
        "podspec_name": spec_name,
        "zip_url": zip_url,
        "zip_action": zip_action,
        "zip_checksum_source": zip_source,
    }
    if need_pod:
        result["podspec_url"] = spec_url
    if need_spm:
        result.update({"spm_repo": spm_repo, "spm_tag": version})

    # ③ COS：两条通道都依赖 zip；podspec 只在 pod 通道上传
    uploaded = []
    cfg_path = os.path.join(work, ".cos.yaml")
    if args.dry_run:
        if zip_action == "dry-run":
            print("    dry-run: would upload %s" % zip_key)
        if need_spm:
            print("    dry-run: would write Package.swift to spm-repo")
        if need_pod:
            print("    dry-run: would upload %s" % spec_key)
    else:
        try:
            write_cos_config(cfg_path, sid, secret, bucket, region)
            if zip_action == "upload":
                cos_upload(local_zip, bucket, zip_key, cfg_path)
                uploaded.append(zip_url)
            if need_pod:
                cos_upload(spec_path, bucket, spec_key, cfg_path)
                uploaded.append(spec_url)
        except SystemExit:
            if uploaded:
                mark_partial(work, result, uploaded,
                             "COS 上传中断，需人工核对已上传对象后升版本号重发")
            raise
        finally:
            if os.path.exists(cfg_path):
                os.remove(cfg_path)
        print("    zip %s" % zip_url)
        if need_pod:
            print("    podspec %s" % spec_url)

    # ④ SwiftPM：推送壳仓库并打 tag
    if need_spm:
        try:
            push_spm_repo(spm_dst, spm_repo, branch, spm_env, version, args.dry_run)
        except SystemExit:
            if uploaded:
                mark_partial(work, result, uploaded,
                             "SwiftPM tag 未推送；COS 产物已上传，需人工补推或升版本号重发")
                print("    COS 已上传：%s" % ", ".join(uploaded))
            raise

    # ⑤ 验收：zip 两条通道都要可读，另各自确认 podspec / tag
    if not args.dry_run:
        try:
            if not remote_exists(zip_url):
                fail("上传后取不到 %s" % zip_url)
            verify_remote_zip(zip_url, checksum, work)
            if need_pod and not remote_exists(spec_url):
                fail("上传后取不到 %s" % spec_url)
            print("    已确认 COS 对象可匿名读取，zip checksum 与本次发布一致")
            if need_spm:
                tags = run(["git", "ls-remote", "--tags", "origin",
                            "refs/tags/%s" % version], spm_dst, spm_env)
                if not tags.strip():
                    fail("tag %s 未出现在壳仓库" % version)
                print("    已确认壳仓库 tag 可远端读取")
        except SystemExit:
            mark_partial(work, result, uploaded,
                         "远端验收未通过；产物可能已发布，需人工核对状态后处理")
            raise

    # ⑥ 收尾：更新固定路径的 latest 别名 podspec（仅 pod 通道）
    if need_pod and latest_key:
        if args.skip_latest:
            print("    已跳过 latest 别名更新（--skip-latest）")
            result["latest_podspec_action"] = "skipped"
        elif args.dry_run:
            print("    dry-run: would upload %s" % latest_key)
            result["latest_podspec_url"] = latest_url
            result["latest_podspec_action"] = "dry-run"
        else:
            try:
                current = latest_current_version(latest_url)
            except SystemExit:
                mark_partial(work, result, uploaded,
                             "版本化 COS 产物已发布成功，但 latest 别名状态检查失败；"
                             "人工核对 %s 后补传，不要重跑同版本号" % latest_url)
                raise
            if current:
                result["latest_podspec_current_version"] = current
            newer = current is None or version_tuple(version) > version_tuple(current)
            if not newer and not args.force_latest:
                print("    latest 保持 %s（本次 %s 非递增，未更新；"
                      "如需回退请加 --force-latest）" % (current, version))
                result["latest_podspec_action"] = "skipped"
            else:
                action = "forced" if not newer else "updated"
                if not newer:
                    print("    --force-latest：允许回退，latest 由 %s 更新为 %s"
                          % (current, version))
                latest_cfg = os.path.join(work, ".cos.yaml")
                try:
                    write_cos_config(latest_cfg, sid, secret, bucket, region)
                    cos_upload(spec_path, bucket, latest_key, latest_cfg)
                except SystemExit:
                    mark_partial(work, result, uploaded,
                                 "版本化 COS 产物已发布成功，但 latest 别名未更新；"
                                 "人工补传 %s 即可，不要重跑同版本号" % latest_key)
                    fail("latest 别名上传失败：%s" % latest_url)
                finally:
                    if os.path.exists(latest_cfg):
                        os.remove(latest_cfg)
                if not remote_exists(latest_url):
                    mark_partial(work, result, uploaded,
                                 "latest 别名已上传但取不到；人工核对 %s" % latest_url)
                    fail("latest 别名上传后取不到 %s" % latest_url)
                result["latest_podspec_url"] = latest_url
                result["latest_podspec_action"] = action
                print("    latest %s" % latest_url)

    result["status"] = "dry-run" if args.dry_run else "ok"
    write_result(work, result)
    return 0


if __name__ == "__main__":
    sys.exit(main())
