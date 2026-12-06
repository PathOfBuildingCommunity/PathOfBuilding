# Antivirus detections

Antivirus products sometimes flag new or recently updated applications as suspicious because of heuristic detection, packaging, or compressed update artifacts. A detection does not by itself prove that a file is malicious.

If Path of Building is blocked or removed during installation or an update:

1. Check that the installer or portable archive came from the official [GitHub Releases](https://github.com/PathOfBuildingCommunity/PathOfBuilding/releases) page.
2. Update your antivirus definitions and run a full scan of the downloaded file.
3. If the detection appears to be a false positive, report it to the antivirus vendor using their false-positive submission process.
4. If an automatic update fails, download the latest release manually from the official Releases page.

Adding an exclusion or disabling antivirus protection is a local security decision. Only do this for a file whose source you trust, and prefer a narrow file-or-folder exclusion over disabling protection globally.

## Checking a file with VirusTotal

You can upload the executable or archive to [VirusTotal](https://www.virustotal.com/) for analysis by multiple engines. Interpret the results carefully:

- A small number of detections can still be a false positive, especially when the detections are heuristic or machine-learning labels.
- A large or consistent set of detections is a reason to stop and investigate rather than run the file.
- VirusTotal results should be considered together with the download source, release information, and antivirus vendor guidance.

If you are unsure about a detection, open an issue and include the Path of Building version, download source, antivirus product, detection name, and any VirusTotal report link. Do not include private build codes, account names, or other personal information unless they are needed to reproduce the problem.
