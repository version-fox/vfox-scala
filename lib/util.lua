-- Copyright 2026 Han Li and contributors
--
-- Licensed under the Apache License, Version 2.0 (the "License");
-- you may not use this file except in compliance with the License.
-- You may obtain a copy of the License at
--
--   http://www.apache.org/licenses/LICENSE-2.0
--
-- Unless required by applicable law or agreed to in writing, software
-- distributed under the License is distributed on an "AS IS" BASIS,
-- WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
-- See the License for the specific language governing permissions and
-- limitations under the License.

--- Versions, download addresses and checksums of the Scala releases.
---
--- Scala 3 and Scala 2.11 and later are downloaded from GitHub. Earlier
--- releases are archives that the download page of each version links: on
--- scala-lang.org, or on GitHub for 2.10.5 to 2.10.7. Their file names follow
--- no single pattern (`scala-2.5.0-final.tar.gz`, `scala-2.7.7.final.tgz`), so
--- the download page of such a version names its archive.
local http = require("http")

local util = {}

util.SEARCH_URL = "https://www.scala-lang.org/download/all.html"
util.DOWNLOAD_PAGE_URL = "https://www.scala-lang.org/download/%s.html"
util.SCALA3_DOWNLOAD_URL = "https://github.com/scala/scala3/releases/download/%s/scala3-%s.%s"
util.SCALA2_DOWNLOAD_URL = "https://github.com/scala/scala/releases/download/v%s/scala-%s.%s"

local function trim(value)
    return (value:gsub("^%s+", ""):gsub("%s+$", ""))
end

--- Splits a name of the download list, such as `Scala 3.9.0 LTS`, into the
--- version (`3.9.0`) and its note (`LTS`).
--- @param name string
--- @return string version
--- @return string note
function util.parse_listing_name(name)
    local version = trim(name):gsub("^Scala ", "")
    local base = version:match("^(.-)%s+LTS$")
    if base then
        return base, "LTS"
    end
    return version, ""
end

--- Lists the versions of the download list page, newest first as the page has them.
--- @param html string
--- @return table Entries of { version = string, note = string }
function util.parse_listing(html)
    local result = {}
    for name in html:gmatch('<div class="download%-elem">.-<a href="[^"]-">([^<]-)</a>.-</div>') do
        local version, note = util.parse_listing_name(name)
        table.insert(result, { version = version, note = note })
    end
    return result
end

--- Returns the major and minor numbers of a version such as `3.5.0` or
--- `2.13.0-M5`, or nil when it does not start with two numbers. A name with a
--- space is not a version: `3.9.0 LTS` is the version `3.9.0` with a note.
--- @param version string
--- @return integer|nil major
--- @return integer|nil minor
function util.major_minor(version)
    local text = version or ""
    if text:find("%s") then
        return nil, nil
    end
    local major, minor = text:match("^(%d+)%.(%d+)")
    if major == nil then
        return nil, nil
    end
    return tonumber(major), tonumber(minor)
end

--- Returns where a version is downloaded from: `scala3` for GitHub's
--- scala3 repository, `scala2` for GitHub's scala repository (Scala 2.11 and
--- later), and `archive` for scala-lang.org.
--- @param version string
--- @return string
function util.source_of(version)
    local major, minor = util.major_minor(version)
    if major == nil then
        error("not a Scala version: " .. tostring(version))
    end
    if major >= 3 then
        return "scala3"
    end
    if major == 2 and minor >= 11 then
        return "scala2"
    end
    return "archive"
end

--- Returns the GitHub download of a version for the platform, or nil for a
--- version that is on scala-lang.org instead.
--- @param version string
--- @param windows boolean
--- @return string|nil
function util.github_url(version, windows)
    local source = util.source_of(version)
    if source == "scala3" then
        return util.SCALA3_DOWNLOAD_URL:format(version, version, windows and "zip" or "tar.gz")
    end
    if source == "scala2" then
        return util.SCALA2_DOWNLOAD_URL:format(version, version, windows and "zip" or "tgz")
    end
    return nil
end

--- Links of a download page that may name an archive: those on scala-lang.org,
--- and those on GitHub, which the pages of 2.10.5 to 2.10.7 use.
util.ARCHIVE_LINK_PATTERNS = {
    "https?://[%w%.%-]*scala%-lang%.org/files/archive/[^\"%s<>']+",
    "https://github%.com/scala/scala/releases/download/[^\"%s<>']+",
}

--- Returns the archive of a version from the links of its download page.
--- Windows takes the zip; elsewhere tar.gz, then tgz. The documentation and
--- tool-support archives, and the .msi and .deb packages, are not the
--- distribution and are skipped. The source archives of GitHub tags are not
--- under `releases/download`, so they are never read.
--- @param html string The download page
--- @param windows boolean
--- @return string|nil
function util.archive_url_from_page(html, windows)
    local extensions = windows and { "zip" } or { "tar.gz", "tgz" }
    for _, extension in ipairs(extensions) do
        for _, pattern in ipairs(util.ARCHIVE_LINK_PATTERNS) do
            for url in html:gmatch(pattern) do
                local file = url:match("([^/]+)$") or ""
                local is_distribution = file:match("^scala%-") ~= nil
                    and not file:find("docs", 1, true)
                    and not file:find("tool-support", 1, true)
                if is_distribution and file:sub(-(#extension + 1)) == "." .. extension then
                    return url
                end
            end
        end
    end
    return nil
end

--- Reads the archive of a version from its download page on scala-lang.org.
--- @param version string
--- @param windows boolean
--- @return string url
function util.archive_url(version, windows)
    local page = util.DOWNLOAD_PAGE_URL:format(version)
    local resp, err = http.get({ url = page })
    if err ~= nil then
        error("cannot read " .. page .. ": " .. tostring(err))
    end
    if resp.status_code ~= 200 then
        error("cannot read " .. page .. ": status_code => " .. tostring(resp.status_code))
    end
    local url = util.archive_url_from_page(resp.body, windows)
    if url == nil then
        error("no archive of Scala " .. version .. " for this platform on " .. page)
    end
    return url
end

--- Returns the address to download a version from, and whether that address is
--- on GitHub, where the release may provide a checksum.
--- @param version string
--- @param windows boolean
--- @return string url
--- @return boolean from_github
function util.download(version, windows)
    local url = util.github_url(version, windows) or util.archive_url(version, windows)
    return url, url:find("^https://github%.com/") ~= nil
end

--- Reads the SHA-256 digest of a `.sha256` file, which holds `<digest>  <name>`.
--- @param text string|nil
--- @return string|nil The digest in lower case
function util.parse_sha256(text)
    local digest = (text or ""):match("^%s*(%x+)")
    if digest == nil or #digest ~= 64 then
        return nil
    end
    return digest:lower()
end

local function read_checksum_file(url)
    local resp, err = http.get({ url = url })
    if err ~= nil or resp == nil or resp.status_code ~= 200 then
        return nil
    end
    return resp.body
end

--- Returns the SHA-256 digest of a GitHub download, or nil if neither file
--- provides one. Without a digest vfox warns and installs as before.
--- @param url string The download address
--- @return string|nil
function util.github_sha256(url)
    local digest = util.parse_sha256(read_checksum_file(url .. ".sha256"))
    if digest then
        return digest
    end

    -- Earlier Scala 3 releases list both archives under dist/target/ in one file.
    local dir, name = url:match("^(.*/)([^/]+)$")
    if not dir then
        return nil
    end
    local sums = read_checksum_file(dir .. "sha256sum.txt") or ""
    for line in sums:gmatch("[^\r\n]+") do
        local hash, path = line:match("^%s*(%x+)%s+%*?(%S+)%s*$")
        if hash and #hash == 64 and path:match("[^/]+$") == name then
            return hash:lower()
        end
    end
    return nil
end

return util
