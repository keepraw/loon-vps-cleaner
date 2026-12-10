from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[2]


def read_yaml(relative: str):
    return yaml.safe_load((ROOT / relative).read_text(encoding="utf-8"))


def test_compose_uses_one_loopback_only_deployment():
    compose = (ROOT / "compose.yaml").read_text(encoding="utf-8")
    config = read_yaml("compose.yaml")
    assert compose.splitlines()[0] == "name: loon-vps-cleaner"
    assert not any(
        variable in compose
        for variable in (
            "COMPOSE_PROJECT_NAME", "DEPLOYMENT_MODE", "PROXY_TYPE",
            "PROXY_DOCKER_NETWORK", "REGISTRY_HOST_PORT", "SUBSTORE_IMAGE",
        )
    )
    assert config["name"] == "loon-vps-cleaner"
    assert set(config["services"]) == {"sub-store", "registry"}
    registry = config["services"]["registry"]
    substore = config["services"]["sub-store"]
    assert registry["ports"] == ["127.0.0.1:8110:8000"]
    assert "ports" not in substore
    assert substore["image"] == "xream/sub-store:2.44.39"
    assert "networks" not in config
    for service in config["services"].values():
        assert "networks" not in service
        assert "container_name" not in service


def test_compose_keeps_data_environment_and_service_policies():
    services = read_yaml("compose.yaml")["services"]
    registry = services["registry"]
    substore = services["sub-store"]
    assert registry["env_file"] == [".env"]
    assert registry["volumes"] == ["./data/registry:/data"]
    assert substore["volumes"] == ["./data/sub-store:/opt/app/data"]
    assert registry["environment"]["SUBSTORE_API"] == (
        "http://sub-store:3000${SUBSTORE_SECRET_PATH}"
    )
    for service in services.values():
        assert service["restart"] == "unless-stopped"
        assert service["security_opt"] == ["no-new-privileges:true"]
        assert service["logging"]["options"] == {"max-size": "10m", "max-file": "3"}


def test_old_deployment_files_and_example_variables_are_removed():
    for relative in (
        "deploy", "Caddyfile", "caddy-sites", "proxy-snippets",
        "install.sh", "update.sh", "upgrade.sh",
    ):
        assert not (ROOT / relative).exists(), relative
    ignore = (ROOT / ".gitignore").read_text(encoding="utf-8")
    for obsolete in ("caddy-sites/", "proxy-snippets/", "compose.override.yaml"):
        assert obsolete not in ignore
    for local_data in (".env", "data/", "backups/"):
        assert local_data in ignore.splitlines()
    example_lines = (ROOT / ".env.example").read_text(encoding="utf-8").splitlines()
    variables = {
        line.partition("=")[0]
        for line in example_lines
        if line.strip() and not line.lstrip().startswith("#") and "=" in line
    }
    assert variables == {
        "DOMAIN", "PUBLIC_BASE_URL", "ADMIN_USER", "ADMIN_HASH",
        "SUBSTORE_SECRET_PATH", "SNAPSHOT_KEY", "FINGERPRINT_KEY",
        "FEED_TOKEN_HK", "FEED_TOKEN_US", "FEED_TOKEN_JP", "FEED_TOKEN_OVERSEAS", "TZ",
    }


def test_setup_keeps_existing_docker_and_requires_host_caddy():
    setup = (ROOT / "setup.sh").read_text(encoding="utf-8")
    assert 'case "$DISTRO_ID" in\n    debian|ubuntu)' in setup
    assert "if ! command -v docker" in setup
    assert "Existing Docker installations are never replaced" in setup
    assert "caddy.service" in setup
    assert "is-active" in setup
    assert "host/bootstrap.sh" in setup
    assert "caddy hash-password" in setup
    assert "docker run" not in setup
    assert "find_free_port" not in setup


def test_setup_checks_registry_and_validates_host_config_before_reloading():
    setup = (ROOT / "setup.sh").read_text(encoding="utf-8")
    start = setup.index("docker compose up -d --build")
    assert "http://127.0.0.1:8110/api/status" in setup
    validate = setup.index("caddy validate --config /etc/caddy/Caddyfile")
    reload = setup.index("systemctl reload caddy")
    assert start < validate < reload
    assert "/etc/caddy/sites/loon-vps-cleaner.caddy" in setup
    assert "reverse_proxy 127.0.0.1:8110" in setup
    assert "basic_auth" in setup


def test_backup_stops_services_and_archives_only_environment_and_data():
    backup = (ROOT / "backup.sh").read_text(encoding="utf-8")
    tar_lines = [line for line in backup.splitlines() if line.lstrip().startswith("tar ")]
    assert len(tar_lines) == 1
    assert tar_lines[0].endswith(' .env data/registry data/sub-store')
    assert 'docker compose stop registry sub-store' in backup
    assert 'docker compose start sub-store registry' in backup
    assert 'trap restore EXIT' in backup
    assert 'chmod 600 "$archive"' in backup
    for obsolete in ("compose.override.yaml", "proxy-snippets", "caddy-sites"):
        assert obsolete not in backup


def test_deployment_docs_describe_host_caddy_and_legacy_migration():
    docs = (ROOT / "DEPLOY.md").read_text(encoding="utf-8")
    for phrase in (
        "/opt/loon-vps-cleaner",
        "127.0.0.1:8110",
        "/etc/caddy/sites/loon-vps-cleaner.caddy",
        "DEPLOYMENT_MODE=standalone",
        "COMPOSE_PROJECT_NAME",
        "host.docker.internal",
        "data/registry",
        "data/sub-store",
    ):
        assert phrase in docs
    sections = [
        line.removeprefix("## ").strip()
        for line in docs.splitlines()
        if line.startswith("## ")
    ]
    assert sections == ["基本信息", "首次部署", "升级", "备份", "恢复", "下线"]
    for readme in ("README.md", "README.zh-CN.md"):
        assert "DEPLOY.md" in (ROOT / readme).read_text(encoding="utf-8")


def test_admin_password_minimum_is_ten_characters_without_complexity_rules():
    setup = (ROOT / "setup.sh").read_text(encoding="utf-8")
    assert "Admin password (at least 10 characters)" in setup
    assert '[ "${#admin_password}" -ge 10 ]' in setup
    assert "at least 16 characters" not in setup
    assert "must include uppercase" not in setup.lower()


def test_dashboard_loads_sections_in_parallel_and_limits_page_size():
    js = (ROOT / "registry/static/app.js").read_text(encoding="utf-8")
    assert "Promise.allSettled([" in js
    assert 'page_size:"40"' in js
    app = (ROOT / "registry/app.py").read_text(encoding="utf-8")
    assert '@app.get("/api/status")\ndef status():' in app
    assert '@app.get("/api/nodes")\ndef list_nodes(' in app


def test_node_list_uses_batched_dom_and_skips_offscreen_paint():
    js = (ROOT / "registry/static/app.js").read_text(encoding="utf-8")
    css = (ROOT / "registry/static/style.css").read_text(encoding="utf-8")
    assert "document.createDocumentFragment()" in js
    assert "$(\"nodes\").append(fragment)" in js
    assert "let nodesLoading = false" in js
    assert '$(\"page-next\").disabled = true' in js
    assert ".node-item{content-visibility:auto" in css
