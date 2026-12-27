# openMINDS_KG_Sync

[![Version Number](https://img.shields.io/github/v/release/ehennestad/openminds-kg-sync?label=version)](https://github.com/ehennestad/openminds-kg-sync/releases/latest)
[![View OMKG Sync Toolbox on File Exchange](https://www.mathworks.com/matlabcentral/images/matlab-file-exchange.svg)](https://se.mathworks.com/matlabcentral/fileexchange/182309-openminds-kg-sync-toolbox)
[![Run tests](https://github.com/ehennestad/openminds-kg-sync/actions/workflows/test-code.yml/badge.svg)](https://github.com/ehennestad/openminds-kg-sync/actions/workflows/test-code.yml)
[![codecov](https://codecov.io/gh/ehennestad/openminds-kg-sync/graph/badge.svg?token=JZNUFC2953)](https://codecov.io/gh/ehennestad/openminds-kg-sync)
[![MATLAB Code Issues](.github/badges/code_issues.svg)](https://github.com/ehennestad/openminds-kg-sync/security/code-scanning)
[![Run Codespell](https://github.com/ehennestad/openminds-kg-sync/actions/workflows/run-codespell.yml/badge.svg)](https://github.com/ehennestad/openminds-kg-sync/actions/workflows/run-codespell.yml)
[![Maintenance](https://img.shields.io/badge/Maintained%3F-yes-green.svg)](https://gitHub.com/ehennestad/openminds-kg-sync/graphs/commit-activity)

Read and write openMINDS metadata in the EBRAINS Knowledge Graph (KG) from MATLAB.

## Description

`kgpull`, `kglist`, `kgquery`, `kgsave` and `kgdelete` turn KG instances into openMINDS_MATLAB instances and back; `kgcount` counts them; `kgsavequery` stores a query that `kgquery` runs; `kgspaces` lists the spaces you can read. `omkg.downloadDatasetFiles` downloads the files of a dataset version from the EBRAINS data-proxy. The curation functions are in the `omkg.curation` namespace: `omkg.curation.release`, `omkg.curation.unrelease` and `omkg.curation.releaseStatus` release instances, withdraw a release and report the release status, and `omkg.curation.move` moves them to another space. Authentication and HTTP go through the EBRAINS-MATLAB toolbox. The public API and its design are written down in [docs/v1-design.md](docs/v1-design.md); changes from v0.x are in the [v1 migration guide](docs/migration/v1.0.0.md).

## Requirements and installation
Requires **MATLAB R2022a** or later, [openMINDS_MATLAB](https://github.com/openMetadataInitiative/openMINDS_MATLAB) v1 and the EBRAINS-MATLAB toolbox, as listed in [requirements.txt](./requirements.txt).

Users or developers who clone the repository using git can use [MatBox](https://github.com/ehennestad/MatBox) to install the requirements:

```matlab
omkgsynctools.installMatBox() % If MatBox is not installed
matbox.installRequirements(path/to/toolboxRootDir)
```

The KG uses openMINDS v4. Select that model version before working with the KG; the toolbox checks it and does not switch it for you:

```matlab
openminds.selectModelVersion("v4.0")
omkg.startup()
```

## Getting started

### Syntax examples

List one page of the people in every space you may read, or in one KG space:
```matlab
[persons, nextPage] = kglist("Person", Size=20)
persons = kglist("Person", Space="common", Size=20)
```

List only the instances whose properties hold given values (text is compared ignoring case):
```matlab
does = kglist("Person", Space="common", Filter=struct("familyName", "Doe"))
```

Look up instances by name with a `Filter` on the type's name property:
```matlab
datasets = kglist("Dataset", Filter=struct("fullName", "My dataset"))
```

Count the instances, with the same `Space`, `Stage` and `Filter` options:
```matlab
numDoes = kgcount("Person", Space="common", Filter=struct("familyName", "Doe"))
```

Download instances, and the instances they link to, one level deep:
```matlab
dataset = kgpull(kgIdentifier, NumLinksToResolve=1)
```

Download the files of a dataset version into a folder, or create empty placeholder files for them with `Virtual=true`. Running it again downloads only what is missing or changed:
```matlab
omkg.downloadDatasetFiles(datasetVersionIdentifier, "data", DryRun=true)   % list the files
omkg.downloadDatasetFiles(datasetVersionIdentifier, "data")
```

List the KG instances that link to an instance, such as the dataset versions that study a subject:
```matlab
[subject, links] = kgpull(subjectIdentifier);
links(links.Property == "studiedSpecimen", :)
```

Run a query stored in the KG. Results in instance shape (with `@id`, `@type` and openMINDS property IRIs) are read as openMINDS instances; `AsOpenMINDS=false` returns any other result as the KG sends it:
```matlab
[results, nextPage] = kgquery(queryIdentifier, Size=50)
rows = kgquery(queryIdentifier, AsOpenMINDS=false)
```

Store a query specification in your private space, and run it by the identifier it returns:
```matlab
queryIdentifier = kgsavequery(fileread("myQuery.json"));
```

Save instances. Linked instances are saved first; a new instance that matches an existing KG instance by its identifying values (for a person, given and family name) is saved to that instance instead of creating a copy:
```matlab
ids = kgsave(someInstance)
```

Delete instances:
```matlab
kgdelete(someInstance)
```

Release instances, read their release status (`"RELEASED"`, `"HAS_CHANGED"` or `"UNRELEASED"`) and withdraw a release:
```matlab
omkg.curation.release(someInstance)
omkg.curation.releaseStatus(someInstance)
omkg.curation.unrelease(someInstance)
```

Move instances to another space before they are released; they keep their KG identifiers:
```matlab
omkg.curation.move(someInstance, "collab-my-collab")
```

List the spaces you can read, with your permissions in each:
```matlab
spaces = kgspaces()
```

Preferences hold the default server, the space for new instances and the default of `kgsave`'s `NewInstanceSaveMode`:
```matlab
omkg.setpref("DefaultSpace", "myspace")
omkg.getpref("DefaultServer")
```

### Getting started tutorial
See the [Getting Started](https://github.com/ehennestad/openminds-kg-sync/blob/main/docs/GettingStarted.md) tutorial

## Contributing
Please see the [Contributing guidelines](.github/CONTRIBUTING.md) and the [Developer notes](.github/DeveloperNotes.md)

## License

This project is available under the MIT License. See the LICENSE file for details.

## Author

Eivind Hennestad (eivihe@uio.no)
University of Oslo / Neural Systems
