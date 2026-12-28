import json
import os
from pathlib import Path
import requests

def gh_request(url: str):
	headers = { 
        "Accept": "application/vnd.github+json",
		"X-GitHub-Api-Version": "2026-03-10",
	}

	token = os.environ.get("GITHUB_TOKEN")
	if token:
		headers["Authorization"] = f"Bearer {token}"

	try:
		response = requests.get(url, headers=headers)
		response.raise_for_status()
	except Exception as error:
		print(f"GitHub request failed for {url}: {error}")
		raise

	return response.json()

def get_build(api_root: str, tag_name: str) -> str:
	ref = gh_request(f"{api_root}/git/ref/tags/{tag_name}")
	target = ref["object"]

	if target["type"] == "tag":
		target = gh_request(target["url"])["object"]

	return target["sha"][:7]

def parse_version(version: str) -> tuple[int, ...]:
	parts = [int(part) for part in version.split(".") if part.isdigit()]
	while parts and parts[-1] == 0:
		parts.pop()

	return tuple(parts)

def get_min_os_version(tag_name: str, base_min_os: str, min_os_bumps: dict[str, str]) -> str:
	release_version = parse_version(tag_name)
	bump_versions = [version for version in min_os_bumps if parse_version(version) <= release_version]
	if not bump_versions:
		return base_min_os

	return min_os_bumps[max(bump_versions, key=parse_version)]

def build_versions(api_root: str, asset_name: str, base_min_os: str, min_os_bumps: dict[str, str], releases: list[dict]) -> list[dict]:
	versions = []

	for release in releases:
		if release.get("prerelease") or release.get("draft"):
			continue

		build_version = get_build(api_root, release["tag_name"])

		for asset in release.get("assets", []):
			if asset.get("name") != asset_name:
				continue

			versions.append(
				{
					"version": release["tag_name"],
					"buildVersion": build_version,
					"date": release["created_at"],
					"localizedDescription": (release.get("body") or "").replace("`", ""),
					"downloadURL": asset["browser_download_url"],
					"size": asset["size"],
					"minOSVersion": get_min_os_version(release["tag_name"], base_min_os, min_os_bumps),
				}
			)

	return versions

def main() -> None:
	api_root = "https://api.github.com/repos/JellyFangThunderBucket/Reynard-Fang"
	source_path = Path(__file__).with_name("source.json")
	releases = gh_request(f"{api_root}/releases")

	source_data = json.loads(source_path.read_text(encoding="utf-8"))
	app = source_data["apps"][0]
	app["versions"] = build_versions(api_root, "Reynard.ipa", "17.4", {}, releases)
	app["trollstore"] = build_versions(api_root, "Reynard-TrollStore.tipa", "14.0", {}, releases)
	app["jailbroken"] = build_versions(api_root, "Reynard-Jailbroken.ipa", "13.0", {}, releases)

	output = json.dumps(source_data, indent=2)
	json.loads(output)
	source_path.write_text(output, encoding="utf-8")

if __name__ == "__main__":
	main()
