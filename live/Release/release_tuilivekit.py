#!/usr/bin/env python3
"""TUILiveKit 发布脚本：external pod + SwiftPM 两条通道，共用一个版本号和一份源码 zip。

产品信息全部在 TUILiveKit/ 配置目录里，改依赖、平台、资源、产物命名都不要改本脚本：
  TUILiveKit/release.json          产品参数、命名规则、模板变量
  TUILiveKit/podspec.tpl           对外 podspec（原生 Ruby）
  TUILiveKit/Package.swift.tpl     壳仓库清单（原生 Swift）

模板里 {{VERSION}} / {{SHA256}} / {{ZIP_URL}} 由脚本运行时注入，
其余 {{XXX}} 从 release.json 的 template_vars 或 --var 取。

本脚本与 room、call、TCGiftPlayerKit 的发布脚本各自独立，不共享模块。

依赖：python3 标准库、coscli、git、curl。
凭据只从环境变量读：GITHUB_TOKEN 经 GIT_CONFIG_* 传给 git 子进程，不进命令行、
不写 .git/config、不进日志；COS 凭证写 0600 临时文件，用完即删。

用法（蓝盾页面上的 Shell 步骤）：
  python3 release_tuilivekit.py --version "${LIVE_VERSION}" \
      --spm-repo "${LIVE_SPM_REPO_URL}"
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
DEFAULT_CONFIG = os.path.join(HERE, "TUILiveKit")
ZIP_TIMESTAMP = (1980, 1, 1, 0, 0, 0)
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


def zip_deterministic(dst, src_dir):
    """固定时间戳 + 排序：同输入必得同字节，否则重复发布会换 checksum。"""
    with zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zo:
        for root, dirs, files in os.walk(src_dir):
            dirs[:] = sorted(d for d in dirs
                             if d not in (".build", ".swiftpm", "__MACOSX", ".git")
                             and not d.startswith("._"))
            for name in sorted(files):
                if name == ".DS_Store" or name.startswith("._"):
                    continue
                fp = os.path.join(root, name)
                info = zipfile.ZipInfo(os.path.relpath(fp, src_dir), date_time=ZIP_TIMESTAMP)
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = 0o100644 << 16
                with open(fp, "rb") as f:
                    zo.writestr(info, f.read())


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
    """报「名字像密钥 + 右侧是够长字面量」，兼容 base64/UserSig 与纯数字 SDKAppID。"""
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
    for key in ("product", "source_dir", "source_files_dir", "resource_dir",
                "zip_name", "podspec_name"):
        if not cfg.get(key):
            fail("release.json 缺少 %s" % key)
    cfg.setdefault("spm_source_subdir", "")
    cfg.setdefault("required_resources", [])
    cfg.setdefault("cos_prefix", "app/tuikit/download/release")
    cfg.setdefault("latest_podspec_key", "")
    cfg.setdefault("branch", "main")
    cfg.setdefault("spm_repo", "")
    cfg.setdefault("template_vars", {})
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
    """确认壳仓库可达、tag 未占用；任何远端读失败都必须中止，不能静默继续。

    git fetch 会重写 FETCH_HEAD，因此先把目标分支 fetch 到显式的
    refs/remotes/origin/<branch>，checkout 用该 ref，避免后续 --tags 的 fetch
    把 FETCH_HEAD 指到默认分支。
    """
    dst = os.path.join(work, "spm-repo")
    os.makedirs(dst, exist_ok=True)
    env = git_env(token)
    run(["git", "init", "-q"], dst, env)
    run(["git", "remote", "add", "origin", repo], dst, env)
    if dry_run:
        return dst, env

    # ls-remote 同时验证地址与凭据；失败立即中止，不能留到上传后才暴露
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


def sync_spm_sources(stage, dst, cfg, package_text):
    """SwiftPM 的 resources 相对 target 目录解析，资源必须放在 Sources/ 下。"""
    sources = os.path.join(dst, "Sources")
    if os.path.isdir(sources):
        shutil.rmtree(sources)
    src_target = os.path.join(sources, cfg["spm_source_subdir"]) if cfg["spm_source_subdir"] else sources
    if cfg["spm_source_subdir"]:
        os.makedirs(sources)
    shutil.copytree(os.path.join(stage, "Sources"), src_target)
    shutil.copytree(os.path.join(stage, "Resources"), os.path.join(sources, "Resources"))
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
    # 一次原子推送：分支与 tag 要么都成功，要么都不动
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
    ap.add_argument("--version", required=True, help="三段版本号，如 0.1.1")
    ap.add_argument("--config", default=DEFAULT_CONFIG, help="配置目录")
    ap.add_argument("--src", default="", help="覆盖源码目录")
    ap.add_argument("--spm-repo", default=os.environ.get("LIVE_SPM_REPO_URL", ""),
                    help="SwiftPM 壳仓库 URL，覆盖配置里的 spm_repo")
    ap.add_argument("--var", action="append", default=[], metavar="KEY=VALUE",
                    help="覆盖 release.json 的 template_vars，可重复")
    ap.add_argument("--channel", choices=["all", "pod", "spm"], default="all")
    ap.add_argument("--branch", default="", help="覆盖配置里的 branch")
    ap.add_argument("--cos-prefix", default="", help="覆盖配置里的 cos_prefix")
    ap.add_argument("--base-url", default="", help="覆盖写进索引的下载链接前缀")
    ap.add_argument("--work", default=os.path.join(tempfile.gettempdir(), "release-tuilivekit"))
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
    src = os.path.abspath(args.src) if args.src else os.path.abspath(
        os.path.join(HERE, cfg["source_dir"]))
    branch = args.branch or cfg["branch"]
    cos_prefix = args.cos_prefix or cfg["cos_prefix"]
    spm_repo = args.spm_repo or cfg["spm_repo"]

    if not os.path.isdir(os.path.join(src, cfg["source_files_dir"])):
        fail("源码目录缺少 %s/：%s" % (cfg["source_files_dir"], src))
    if not os.path.isdir(os.path.join(src, cfg["resource_dir"])):
        fail("源码目录缺少 %s/：%s" % (cfg["resource_dir"], src))
    for rel in cfg["required_resources"]:
        path = os.path.join(src, rel)
        if not os.path.exists(path):
            fail("资源缺失：%s" % rel)
        if os.path.isdir(path) and not any(os.scandir(path)):
            fail("资源目录为空：%s（空目录不会进 zip）" % rel)

    need_pod = args.channel in ("all", "pod")
    need_spm = args.channel in ("all", "spm")
    if need_spm and not spm_repo:
        fail("SwiftPM 通道需要配置 spm_repo 或 --spm-repo（或 LIVE_SPM_REPO_URL）")

    sid = os.environ.get("COS_SECRET_ID", "")
    secret = os.environ.get("COS_SECRET_KEY", "")
    token = os.environ.get("GITHUB_TOKEN", "")
    bucket = cfg.get("cos_bucket", "")
    region = cfg.get("cos_region", "")
    if not bucket or not region:
        fail("release.json 需要 cos_bucket / cos_region")

    # 防呆与凭据/工具检查只对真实发布生效，且按通道分别要求，互不牵连
    if not args.dry_run:
        for name, expected, actual in (("COS_BUCKET", bucket, os.environ.get("COS_BUCKET", "")),
                                       ("COS_REGION", region, os.environ.get("COS_REGION", ""))):
            if actual and actual != expected:
                fail("%s=%s 与配置里的 %s 不一致，检查流水线变量" % (name, actual, expected))
        if need_pod:
            if not sid or not secret:
                fail("缺少环境变量 COS_SECRET_ID / COS_SECRET_KEY")
            if shutil.which("coscli") is None:
                fail("PATH 里没有 coscli")
        if need_spm and not token:
            fail("缺少环境变量 GITHUB_TOKEN")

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

    # ① 组发布副本：只取配置指定的源码目录与资源目录
    stage = os.path.join(work, "stage")
    os.makedirs(stage)
    shutil.copytree(os.path.join(src, cfg["source_files_dir"]),
                    os.path.join(stage, "Sources"))
    shutil.copytree(os.path.join(src, cfg["resource_dir"]),
                    os.path.join(stage, "Resources"))
    scan_secrets(stage)

    # ② 确定性 zip 与 checksum
    zip_path = os.path.join(work, zip_name)
    zip_deterministic(zip_path, stage)
    checksum = sha256_file(zip_path)
    variables["SHA256"] = checksum
    print("%s %s -> %s (%.1f MB)  bucket=%s/%s" % (
        product, version, args.channel,
        os.path.getsize(zip_path) / 1024 / 1024, bucket, region))
    print("    sha256 %s" % checksum)

    # ③ 渲染模板
    spec_text = render(read_template(config_dir, "podspec.tpl"), variables, "podspec.tpl")
    package_text = render(read_template(config_dir, "Package.swift.tpl"),
                          variables, "Package.swift.tpl")
    spec_path = os.path.join(work, spec_name)
    with open(spec_path, "w", encoding="utf-8") as f:
        f.write(spec_text)
    with open(os.path.join(work, "Package.swift"), "w", encoding="utf-8") as f:
        f.write(package_text)

    # ④ 远端前置检查：全部排在任何远端写操作之前
    spm_dst = None
    spm_env = None
    if need_spm:
        spm_dst, spm_env = prepare_spm_repo(spm_repo, branch, work, token,
                                            version, args.dry_run)
        sync_spm_sources(stage, spm_dst, cfg, package_text)
        scan_secrets(spm_dst)
    if need_pod and not args.dry_run:
        require_absent([("zip", zip_url), ("podspec", spec_url)])

    source_commit = ""
    try:
        source_commit = subprocess.run(["git", "-C", src, "rev-parse", "HEAD"],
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
        "zip_name": zip_name,
        "podspec_name": spec_name,
    }
    if need_pod:
        result.update({"zip_url": zip_url, "podspec_url": spec_url})
    if need_spm:
        result.update({"spm_repo": spm_repo, "spm_tag": version})

    # ⑤ external pod：上传 zip 与 podspec
    uploaded = []
    if need_pod:
        if args.dry_run:
            print("    dry-run: would upload %s" % zip_key)
            print("    dry-run: would upload %s" % spec_key)
        else:
            cfg_path = os.path.join(work, ".cos.yaml")
            try:
                write_cos_config(cfg_path, sid, secret, bucket, region)
                cos_upload(zip_path, bucket, zip_key, cfg_path)
                uploaded.append(zip_url)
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
        print("    podspec %s" % spec_url)

    # ⑥ SwiftPM：推送壳仓库并打 tag
    if need_spm:
        try:
            push_spm_repo(spm_dst, spm_repo, branch, spm_env, version, args.dry_run)
        except SystemExit:
            if uploaded:
                mark_partial(work, result, uploaded,
                             "SwiftPM tag 未推送；COS 产物已上传，需人工补推或升版本号重发")
                print("    COS 已上传：%s" % ", ".join(uploaded))
            raise

    # ⑦ 验收：两条通道各自确认远端可见
    if not args.dry_run:
        try:
            if need_pod:
                for url in (zip_url, spec_url):
                    if not remote_exists(url):
                        fail("上传后取不到 %s" % url)
                print("    已确认 COS 对象可匿名读取")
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

    # ⑧ 收尾：更新固定路径的 latest 别名 podspec（仅 pod 通道）
    #    放在验收之后，保证 latest 只指向已确认可匿名读取的版本化产物。
    #    latest 不参与 ④ 的 require_absent 404 检查（它本来就要被覆盖）。
    #    默认只在版本号递增时覆盖；回退或相等必须显式加 --force-latest。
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
