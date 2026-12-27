# openMINDS KG Sync v1: design

This document fixes what version 1.0.0 of openMINDS KG Sync promises, how its read and save paths work, what changed from v0.x, and how it compares with [fairgraph](https://github.com/HumanBrainProject/fairgraph), the Python library for the same Knowledge Graph (KG).

## What v1 means

v1 is reached when three things hold:

1. **Stable API.** The functions, options, preferences, error identifiers and types listed under [Public API](#public-api) keep their names and meaning until v2. Everything under `omkg.internal` can change in any release.
2. **Performant.** Reading scales with the number of nodes, not requests: `kgpull` makes one bulk request per link level, `kglist` one request per page. Numbers are under [Replay and benchmark](#replay-and-benchmark).
3. **Free of known bugs.** Every known failure on real KG data is fixed or listed under [Open questions](#open-questions) with its owner.

## Requirements

- openMINDS_MATLAB v1 (developed on `main` of `ehennestad/openMINDS_MATLAB`; see `requirements.txt`).
- EBRAINS-MATLAB (`ebrains.kg.api.InstancesClient`, `ebrains.kg.api.QueriesClient`) for HTTP and authentication, and `ebrains.bucket.sync.fromBucket` and `ebrains.bucket.createVirtualBucket` for the files `omkg.downloadDatasetFiles` reads from the data-proxy.
- The openMINDS model version the KG uses, selected with `openminds.selectModelVersion`. The `KgOpenMINDSVersion` preference names it (default 4, i.e. `"v4.0"`); every public function calls `omkg.internal.checkEnvironment`, which errors with `OMKG:checkEnvironment:OpenMindsVersionMismatch` when another version is active.

## Public API

### Functions

The functions for reading and writing KG instances are at the top level, with the prefix `kg`. The functions that change an instance's release status or space, which curators use, are in the `omkg.curation` namespace. `omkg.downloadDatasetFiles`, which downloads files from the data-proxy rather than instances from the KG, is in the `omkg` namespace.

| Function | Purpose |
| --- | --- |
| `kgpull(identifiers, Name=Value)` | Download instances by KG identifier (UUID or KG IRI). The second output is a table of the KG instances that link to each requested instance. |
| `kglist(type, Name=Value)` | List one page of the instances of an openMINDS type, optionally only those whose properties hold given values. |
| `kgcount(type, Name=Value)` | Count the instances of an openMINDS type, optionally only those whose properties hold given values. |
| `omkg.downloadDatasetFiles(target, folder, Name=Value)` | Download the files of a dataset version (or of a dataset with one version) from the data-proxy bucket of its file repository, or create empty placeholders for them. |
| `kgquery(query, Name=Value)` | Run a stored query (by UUID or KG IRI) or a query specification (JSON text), and return one page of results as openMINDS instances, or as the KG returns them. |
| `kgsavequery(query, Name=Value)` | Store a query specification in the KG, as a new query or in place of a stored one, and return its KG IRI for `kgquery`. |
| `kgsave(instances, Name=Value)` | Create or update instances, and the linked instances they reach. Takes an `openminds.Node` array or the cell array `kgpull` and `kglist` return for mixed types. The second output is a table of what was written (action, type, name, KG IRI, space, matched, payload). |
| `kgdelete(target, Name=Value)` | Delete instances, by instance or by identifier. |
| `omkg.curation.release(target, Name=Value)` | Release instances, by instance or by identifier. Only the given instances are released. |
| `omkg.curation.unrelease(target, Name=Value)` | Withdraw the released version of instances; they stay as drafts. A released instance must be unreleased before it can be deleted or moved. An instance that is not released is skipped; after a failure the rest are still unreleased, and the error lists the failed ones. |
| `omkg.curation.move(target, space, Name=Value)` | Move instances to another KG space. They keep their KG identifiers; a released instance cannot be moved. |
| `omkg.curation.releaseStatus(target, Name=Value)` | The release status of each instance itself: `"RELEASED"`, `"HAS_CHANGED"` or `"UNRELEASED"`. |
| `kgspaces(Name=Value)` | List the KG spaces the user can read, with the user's permissions in each, as a table. |
| `omkg.getpref(name)`, `omkg.setpref(name, value)` | Read and set preferences. |
| `omkg.downloadControlledInstances(Name=Value)` | Fill the local lookup from KG IRIs of controlled instances to their openMINDS IRIs. |
| `omkg.startup`, `omkg.toolboxdir`, `omkg.toolboxversion` | Set up the path; locate the toolbox; report its version. |
| `omkg.KGMetadataStore(Name=Value)` | A metadata store for `openminds.Collection`: `Collection.fromStore(store)` loads as `kgpull` does, `collection.save()` writes as `kgsave` does. |
| `omkg.enum.SaveMode` | `Update` or `Replace`, the `SaveMode` of `kgsave`. |

### Options

| Function | Option | Default | Meaning |
| --- | --- | --- | --- |
| `kgpull` | `NumLinksToResolve` | `0` | Link levels to download; links beyond stay references. |
| | `Stage` | `["IN_PROGRESS", "RELEASED"]` | Stages to look in, in order of preference: the draft, else the released version. A pull, edit and save then starts from the latest edits. Reading drafts needs read rights on their space. Every instance is read through the bulk endpoint, which leaves out a draft the user may not read, and is then looked up in the next stage. A single identifier is read that way too (see [Read path](#read-path)), and one that no stage returns raises `OMKG:kgpull:NothingRead`. |
| | `Server`, `Client` | preference, new client | KG server; API client (tests pass a mock). |
| `kglist` | `Space` | `""` | KG space; `""` lists every space the user may read, `"auto"` picks the space from the space table. |
| | `Stage` | `"RELEASED"` | One stage. |
| | `Filter` | none | Struct of property names and values; list only instances whose properties hold every value (text compared ignoring case, links by identifier). |
| | `From`, `Size` | `0`, `100` | Paging; the second output `nextPage` lists the next page. A size is always sent: the KG returns every instance and ignores `from` in a request without one. |
| | `Server`, `Client`, `QueryClient` | preference, new clients | `QueryClient` runs the `Filter` query. |
| `kgcount` | `Space`, `Stage`, `Filter` | as `kglist` (`Space` `""`: every readable space) | Without `Filter` the count is the total one `listInstances` response reports; with `Filter` the identifiers the `Filter` query returns are counted, 1000 per request. |
| | `Server`, `Client`, `QueryClient` | preference, new clients | |
| `omkg.downloadDatasetFiles` | `Files` | empty (every file) | Wildcard patterns of the files to download, matched against each file's path in the repository: `"*.nwb"`, `"sub-01/*"`, `"*_ephys*"`; a pattern with `/` at its start or inside it matches from the root (`"/sub-01"`), and one with no `/` or only a trailing one at any depth (`"sub-01/"`). Passed to the `Include` option of `ebrains.bucket.sync.fromBucket`, with the rules of its `Exclude` patterns. Not with `Virtual=true`, which creates a placeholder for every file; a download with `Files` into such a folder replaces the matching placeholders. |
| `omkg.downloadDatasetFiles` | `Virtual` | `false` | Create empty placeholder files (`ebrains.bucket.createVirtualBucket`) instead of downloading (`ebrains.bucket.sync.fromBucket`). |
| | `DryRun` | `false` | List the files a download would fetch; not with `Virtual`. |
| | `Server`, `Client`, `BucketClient` | preference, new clients | `BucketClient` is the data-proxy client. |
| `kgquery` | `Parameters` | none | Values of the query's filter parameters, a struct. |
| | `Stage` | `"RELEASED"` | One stage. |
| | `Spaces` | every readable space | Restrict the results to these spaces. |
| | `From`, `Size` | `0`, `100` | Paging; the second output `nextPage` returns the next page. A size is always sent, as for `kglist`. |
| | `AsOpenMINDS` | `true` | Read the results as openMINDS instances; `false` returns the decoded KG data. |
| | `Server`, `Client` | preference, new `QueriesClient` | |
| `kgsavequery` | `Identifier` | `""` | A stored query to replace: it is deleted and the new query is stored under the same UUID in its space, because the KG merges a query sent to an existing record into it. An unused UUID stores a new query under it; the UUID of another instance is refused. The query is checked to be a JSON object before any request, and the old query is stored again if storing the new one fails. `""` stores a new query under a new UUID. |
| | `Space` | `"myspace"` | Space of a new query. With the `Identifier` of a stored query it must name that query's space. |
| | `Server`, `Client`, `InstanceClient` | preference, new `QueriesClient`, new `InstancesClient` | `InstanceClient` looks up the instance under `Identifier` and deletes the stored query. |
| `kgsave` | `Space`, `Server` | preferences | Space for new instances; KG server. |
| | `SaveMode` | `Update` | `Update` sends the properties changed since the instance was read or last saved (all set properties when there is no record) and never clears a KG value; `Replace` sends the whole instance. |
| | `NewInstanceSaveMode` | `NewInstanceSaveMode` preference | `"match"` or `"create"`, see [Save path](#save-path). |
| | `Client`, `QueryClient`, `Verbose` | new clients, `true` | |
| | `DryRun` | `false` | Run queries and checks, log the writes with their payloads, write nothing. |
| `kgdelete` | `Server`, `Client`, `Verbose` | preference, new client, `true` | |
| `omkg.curation.release`, `omkg.curation.unrelease`, `omkg.curation.releaseStatus`, `omkg.curation.move` | `Server`, `Client` | preference, new client | |
| `kgspaces` | `Server`, `Client` | preference, new `SpacesClient` | |

`omkg.KGMetadataStore` takes `Identifiers` (the instances `load` downloads), the options of `kgpull` and the options of `kgsave`, all fixed when the store is created. `kgpull` and `kgsave` are for instances; the store is for a whole collection.

Each option is defined once, as a property of an options class: `omkg.internal.PullOptions` and `omkg.internal.SaveOptions`, which share `omkg.internal.ConnectionOptions` (`Server`, `Client`), and `omkg.internal.StoreOptions`, which inherits both. `kgpull`, `kgsave` and the store declare their name-value arguments with `options.?<class>`, so names, sizes and validation cannot differ. Defaults that depend on the preferences or need a new client are filled by `omkg.internal.resolveOptions` when the call starts. All option and preference names are PascalCase.

### Preferences

| Preference | Default | Meaning |
| --- | --- | --- |
| `DefaultServer` | `"preprod"` | KG server used when a call names none. |
| `DefaultSpace` | `"myspace"` | KG space for new instances. |
| `KgOpenMINDSVersion` | `4` | Major openMINDS version the KG uses. |
| `ControlledInstanceCacheFolder` | `""` (the `omkg` folder under `userpath`) | Folder of the controlled instance lookup file. |
| `NewInstanceSaveMode` | `"match"` | Default of the `kgsave` option of the same name. |

Preferences are saved as a struct in `OMKGPreferences.mat` in `prefdir`.

### Errors

| Identifier | Raised when |
| --- | --- |
| `OMKG:checkEnvironment:OpenMindsVersionMismatch` | The active openMINDS model version is not the one `KgOpenMINDSVersion` names. |
| `OMKG:kgpull:NothingRead` | None of the requested instances could be read. |
| `OMKG:Filter:InvalidFilter` | A `Filter` value of `kglist` or `kgcount` cannot be matched in a KG query: an empty value, a linked instance without a KG identifier, or an embedded instance without identifying values. |
| `OMKG:downloadDatasetFiles:SeveralVersions` | `omkg.downloadDatasetFiles` was given a dataset with several versions; the message lists them. |
| `OMKG:downloadDatasetFiles:NoRepository` | The dataset version has no file repository, or it could not be read. |
| `OMKG:downloadDatasetFiles:UnsupportedRepository` | The repository IRI is neither a data-proxy bucket nor a CSCS object store container. |
| `OMKG:kgquery:NotInstanceShaped` | `kgquery` with `AsOpenMINDS` `true` got a result without `"@id"` or `"@type"`. |
| `OMKG:kgsavequery:InvalidQuery` | `kgsavequery` was given text that is not a JSON object; nothing is sent. |
| `OMKG:kgsavequery:NotAQuery` | `kgsavequery` was given the `Identifier` of a KG instance that is not a stored query, or of a record with the query type that also has another type or openMINDS properties. |
| `OMKG:kgsavequery:SpaceMismatch` | `kgsavequery` was given a `Space` other than the space of the stored query under `Identifier`. |
| `OMKG:kgsavequery:ReplaceFailed` | The stored query under `Identifier` was deleted and storing the new one failed; the old query is stored again, and the message says whether that worked and, when it did not, names the file in `tempdir` that holds the old query. |
| `OMKG:kgsavequery:ReplaceUncertain` | Storing the new query ended in a timeout, 502 or 504, and a query is stored under `Identifier`, most likely the new one; the old query is not stored again. |
| `OMKG:curation:UnreleaseFailed` | `omkg.curation.unrelease` could not unrelease one or more released instances; the others are unreleased, and the message lists the failed ones. |
| `OMKG:kgsave:InvalidInstances` | `kgsave` or the store's `save` was given something other than openMINDS instances. |
| `OMKG:KGMetadataStore:NoIdentifiers` | `load` of an `omkg.KGMetadataStore` created without `Identifiers`. |
| `OMKG:kgsave:SaveFailed` | Saving an instance failed; the KG or client error is `ME.cause{1}`. |
| `OMKG:KGMetadataStore:AmbiguousMatch` | `"match"` found several KG instances with the same identifying values (as the cause of `SaveFailed`). |
| `OMKG:kgsave:LibraryCheckFailed` | `"match"` found a KG instance of a type with library instances, and it could not be read to check whether it is one (as the cause of `SaveFailed`). Nothing is written to it. |
| `OMKG:kgsave:UnsupportedLibraryInstance` | `"match"` found an openMINDS library instance whose IRI cannot be linked, such as one with a slash in the instance name (as the cause of `SaveFailed`). Nothing is written to it. |
| `OMKG:kgsave:EmbeddedObjectOutOfPlace` | `omkg.internal.KGSerializer` met an object that was read embedded in another instance or property, which would be written as a link to a blank node. `kgsave` puts a copy in its place before it serializes, so this marks a defect in `kgsave`. |
| `OMKG:KGMetadataStore:ReplaceWouldDeleteValues` | `SaveMode` `Replace` would delete KG values that were left out when the instance was read. Raised before anything is written. |
| `OMKG:KGMetadataStore:ReplaceOnMatchedInstance` | `SaveMode` `Replace` would overwrite a KG instance that a local instance without a KG identifier matches. Raised before anything is written. |

Warnings: `OMKG:KGDeserializer:ChangedValues` lists, once per read, every value changed or dropped to fit openMINDS. openMINDS_MATLAB's `openMINDS:Deserializer:UnreadableNodes` lists nodes that could not be read. `OMKG:kgsave:EmbeddedObjectNotSaved` lists objects embedded in a link property that `kgsave` was given without the instance that holds them; they are not saved. `OMKG:kgsave:LibraryMatchDropsValues` names the local values of a new instance that the library instance it matches does not hold; they are not saved.

## Read path

`kgpull`, `kglist` and `omkg.KGMetadataStore.load` share one pipeline (`kgpull` and the store through `omkg.internal.kg.pullGraph`):

1. **Download.** `kglist` asks for one page (`InstancesClient.listInstances`). With `Filter` it runs a query for the identifiers of the matching instances instead (`QueriesClient.runDynamicQuery`, built by `omkg.internal.kg.buildExistenceQuery` from an instance of the type that holds the filter values, so the values are validated as property values), then downloads them in one bulk request with `downloadGraph`. `kgpull` calls `omkg.internal.kg.downloadGraph`: one bulk request (`getInstancesBulk`) for the requested nodes, then one per link level up to `NumLinksToResolve`. A single requested node is read through the bulk endpoint as well, with `RawOutput=true` and one request per stage, because `getInstancesBulk` sends one identifier to `GET /instances/{id}`. That endpoint checks the `MINIMAL_READ` right on the instance's space before it looks at the stage, so a user without curator rights in the space is refused with HTTP 403 in every stage, while the bulk endpoint checks the read right of each stage and returns the released version (kg-core source at commit 0994808; not checked against the live KG). Only links to KG IRIs are followed.
2. **Library instances.** A link on a property that accepts a type with library instances (`openminds.internal.listControlledInstances`: species, units, licenses, brain atlas versions, ...) is looked up in `omkg.internal.ControlledInstanceCache`, a file that maps KG IRIs to openMINDS IRIs. Unknown ones are downloaded once, in the same bulk request style, and recorded. The requested nodes that are library instances are recorded as well, since they are not downloaded again as linked nodes; they keep their KG IRI themselves. Such a link is read as the matching instance of the local openMINDS library.
3. **Prepare.** `omkg.internal.KGDeserializer.parseToStructs` turns each KG node into the struct openMINDS reads: KG field names become property names, KG bookkeeping fields are removed (`omkg.internal.kg.simplifyNode`), properties stored under pre-v4 names are moved (`src/omkg/resources/defaults/legacy_property_names.json`), and values in a form openMINDS does not accept are changed when the meaning is clear (a number or KG UUID written as text, a timestamp in a date-only property) and dropped otherwise.
4. **Build.** openMINDS_MATLAB's `openminds.base.Deserializer` builds one instance per node and wires links between the nodes of the read; links to nodes outside the read stay references. With `UnreadableNodePolicy` "warning" it records list-rule violations in `SchemaViolations` instead of failing the node, and leaves out, with a warning, a node whose links cannot be wired.
5. **Report.** One `OMKG:KGDeserializer:ChangedValues` warning per read. The paths of the values left out are written to `omkg.internal.DroppedValueLog`, which the save path reads.

## Save path

`kgsave` and `omkg.KGMetadataStore.save` call `omkg.internal.kg.saveInstances`, which builds one `omkg.internal.KGInstanceWriter` for the call and calls `save` on each instance. The writer records each instance it writes and skips it when it is reached again, and never writes a library instance. For one instance:

1. Linked instances are saved first, the same way (unless the instance matches a library instance, see 4); their KG IRIs are written back to them, so the parent's payload links to them. Library instances are not saved: the link goes out with the openMINDS IRI, which the KG resolves against the `schema:identifier` of its controlled instances. An instance is a library instance when its identifier is an openMINDS instance IRI, whatever its type: the library also holds licenses and content types.
2. Embedded instances are written inside the parent's payload (`omkg.internal.KGSerializer`, expanded property names, empty properties left out). So is an object that the KG embeds in a property openMINDS defines as a link: `omkg.internal.EmbeddedObjectRecord` keeps the instance and property it was read from, and the save writes it back embedded there. Assigned to another instance or property, it is replaced by a copy that is saved and linked like any new instance; `EmbeddedObjectRecord` keeps the copy, so later saves in the session link to the same one, after giving it the values that changed in the object since the copy last took them, so that such an edit is sent as an update and an edit of the copy itself is kept (a dry run keeps its copies to itself and undoes those values). Instances are visited by object, since two objects can have the same KG identifier. Saving such an object without the instance that holds it writes nothing and gives the warning `OMKG:kgsave:EmbeddedObjectNotSaved`. Assign a new instance to the property to store a link instead.
3. An instance with a KG IRI is updated (`SaveMode` `Update`, partial payload) or replaced (`Replace`). `Update` compares the payload with the values recorded for that KG IRI in `omkg.internal.ReadValueRecord` and sends only the properties whose value differs; with no differing property it sends nothing and logs `"unchanged"`. `omkg.internal.KGDeserializer.deserialize` records every KG instance it reads (`kgpull`, `kglist`, `kgquery`, the store's `load`), serialized as `kgsave` would send it, and the writer records what the KG holds after each create, update and replace. Without a record (an instance loaded from a MAT file, or read in another session) every property that holds a value is sent. A property cleared locally is never sent by `Update`, so it stays set in the KG; use `Replace` to clear it.
4. An instance without one (a blank node `_:<uuid>`) is matched or created, by `NewInstanceSaveMode`:
   - `"match"`: one existence query (`QueriesClient.runDynamicQuery`, stage `IN_PROGRESS`) for a KG instance of the same type whose identifying properties hold the same values. The identifying properties per type are fairgraph's `existence_query_properties` for openMINDS v4, in `src/omkg/resources/defaults/identifying_properties.json` (written by `tools/scripts/generate_identifying_properties.py`, which records the fairgraph commit). One match is saved to with `SaveMode`, unless it is a library instance: then nothing is written and the instance is given the library's openMINDS IRI (read from the KG node and kept in `ControlledInstanceCache`), and the log has a row with the action `"library"`. Only types with library instances are checked. A matched node that cannot be read, or whose `schema:identifier` holds an openMINDS instance IRI that cannot be linked, stops the save with an error instead of being written. This match is looked for before the linked instances are saved, so none are created for an instance that is not written; they are saved only if another instance links to them or they were passed to `kgsave` themselves. A linked instance among the identifying values that is not saved yet (the DOI of a `BrainAtlas`) is looked up first, without saving it: if the KG does not have it, no KG instance can match. In a dry run the instance holds that IRI only until the call ends, so the payloads link to it as a real save does. An instance without a match is created; several raise `AmbiguousMatch`. An instance whose query cannot be built (no identifying properties for its type, an empty identifying value) is created. Within one `kgsave` call, a second instance with the same identifying values is matched to the one just created, since the KG's query endpoint does not list a new instance at once. A dry run does the same: a linked instance it would create stands in its queries for the KG IRI a real save would give it.
   - `"create"`: always create.
   A created instance keeps the UUID of its blank node identifier as KG UUID.
5. With `SaveMode` `Replace`, `KGInstanceWriter.assertReplaceKeepsValues` first walks every instance the call would write and refuses, before any write, when one of them would delete KG values:
   - an instance without a KG identifier matches a KG instance (`OMKG:KGMetadataStore:ReplaceOnMatchedInstance`). The local instance was never read from the KG, so replacing would clear every KG value it does not hold. To replace, pull the KG instance and edit it; to add values, save with `Update`. The existence queries run by this check are not run again by the save.
   - `DroppedValueLog` lists values that the read of one of them left out (`OMKG:KGMetadataStore:ReplaceWouldDeleteValues`).

Instances are saved in array order and nothing is rolled back: after an error, the instances before the failed one stay saved.

## Changes from v0.x

| v0.x | v1 |
| --- | --- |
| `kgpull(identifier)`, one identifier | `kgpull(identifiers)`, a string array, one bulk request |
| `kglist(type, filterProperty=, filterValue=, from=, size=, space=, stage=)` | `Filter=struct(property, value, ...)`, `From`, `Size`, `Space`, `Stage` |
| `kgsave(..., space=)` | `Space` |
| `kgsave(..., MetadataStore=store)` | removed; every setting is a `kgsave` option |
| new instances always created | `NewInstanceSaveMode`, default `"match"`; pass `"create"` for the old behaviour |
| `SaveMode="Replace"` always allowed | refused when the read left values out, and onto a KG instance found by `"match"` |
| `omkg.util.*`, `omkg.validator.*`, `omkg.constants` | `omkg.internal.util.*`, `omkg.internal.validator.*`, `omkg.internal.constants` (internal) |
| `omkg.sync.downloadMetadata` | removed; use `kgpull` |
| preference `ControlledInstanceIdentity` | removed; links to library instances are always read from the library |
| preferences in `OMKGToolboxPreferences.mat` | `OMKGPreferences.mat`; earlier values are not read, so preferences return to their defaults once |
| openMINDS_MATLAB v0.12 / v0.13 from File Exchange | openMINDS_MATLAB v1 |

## Replay and benchmark

`omkg.test.replay.KgRecordingReplayTest` and `tools/benchmarks/benchmarkKgRecording.m` read a recording of released KG responses (folder named by `OMKG_KG_RECORDING`; not kept in this repository). Run on 2026-12-16 with a recording of 169 types and 2,102 distinct nodes, openMINDS_MATLAB fork `main` at b9a2e8aa, model v4.0, MATLAB R2026a, on a laptop, in a MATLAB session other work also used:

| Read | Result | Time |
| --- | --- | --- |
| Load the recording | 2,102 nodes | 2.0 s |
| `kglist`, one page per type | 2,099 of 2,102 nodes read | 72.3 s (about 34 ms per node) |
| `kgpull` of all nodes in one call | 2,099 of 2,102 nodes read | 112.8 s (about 54 ms per node) |

Runs of the one-call `kgpull` in the same session, on 695a7a27 and b9a2e8aa, took between 81 s and 117 s, so differences below about 40 % are not resolved by these numbers.

Nodes not read, by cause. The test lists these three nodes in `ExpectedUnread` and fails on any other unread node, and on a listed node that starts to be read.

| Nodes | Cause | Where |
| --- | --- | --- |
| 2 | Types not in openMINDS v4 (Phenotype, StimulusType) | by design |
| 1 | A GRID IRI in the `www.` form, which the v4 GRIDID pattern rejects | openMINDS schema pattern |

Values that were read with a change are reported, not lost: in the one-call `kgpull`, 133 values in 81 nodes were changed or dropped to fit v4.0, 70 nodes carry properties v4.0 does not have, 15 nodes link to openMINDS library instances the library lacks (brain atlas versions such as `AAL1_SPM2-vbeta1`), and 3 PipetteUsage nodes link through `hasPart` to a type the property does not accept; those links stay references.

Profiling `kglist` (120 nodes, 6 types, before the openMINDS link-wiring changes) put about 84 % of the time in openMINDS_MATLAB (`StructAdapter.fromStruct`, the `Node` constructor and its property listeners, link wiring, `mustBeListOfUniqueItems`) and about 16 % in `KGDeserializer` preparation. About 10 `Node` objects are built per listed node (references, embedded values, controlled terms). Reading the same nodes in one call took 195 s in download order and 100 s sorted by type: every function made the same number of calls, and each took about twice as long when the classes of successive instances alternate. `openminds.base.Deserializer` therefore builds the nodes of a document grouped by type and returns them in document order. Sorting the nodes by type in `omkg.internal.kg.pullGraph` as well gave 84.2 s against 81.3 s without, so kg-sync leaves the order to the deserializer. A v0.x baseline on the same recording was not run.

## fairgraph parity

fairgraph reference: commit 61b922f (0.17 development), `fairgraph/kgobject.py` and `fairgraph/client.py`. Issue numbers refer to [ehennestad/openminds-kg-sync](https://github.com/ehennestad/openminds-kg-sync/issues).

| Capability | fairgraph | openMINDS KG Sync | Status |
| --- | --- | --- | --- |
| Read by id | `KGObject.from_id`, `from_uuid`, `from_uri` | `kgpull` | done |
| Read several at once | per id | `kgpull(identifiers)`, one bulk request | done |
| Follow links | `follow_links` | `NumLinksToResolve` | done |
| Release status | `release_status` / `scope` per call | `Stage` per call (`kgpull` a preference order, draft first; `kglist`, `kgcount` and `kgquery` one stage, `"RELEASED"`) | done per call, no session-wide mode (see [Release status per call](#release-status-per-call)); fairgraph's `"any"`, which merges both stages in one listing, is not in v1 (D8): `kglist` and `kgquery` read one stage per call |
| Controlled terms | links to the `controlled` space | read from the local openMINDS library | done |
| Embedded and mixed-type values | yes | yes | done |
| List across spaces | `list` without `space` | `kglist` without `Space` (the default) lists every readable space, with or without `Filter` | done |
| List with filters | `list(**filters)`, several filters | `kglist(type, Filter=struct(...))`, several filters, equals only, on literals, links and embedded instances | done; no `"contains"` or other operators, no filters across links |
| Count | `count` | `kgcount(type, Space=, Stage=, Filter=)` | done; with `Filter` the matches are counted 1000 per request, so N matches take ceil(N/1000) + 1 requests, because `QueriesClient.runDynamicQuery` does not return the total the KG reports |
| Look up by name | `by_name` | `kglist` with `Filter` on the name property, such as `kglist("Dataset", Filter=struct("fullName", "My dataset"))` | done via `kglist` `Filter`; equals ignoring case only, no `"contains"` or `"within"` |
| Existence check before create | `exists`, `existence_query_properties`, `existence_match` | `NewInstanceSaveMode="match"`, same properties, equals only | done; no cache across calls, no `"contains"` |
| Create and update | `save` | `kgsave` | done |
| Replace | `save(replace=True)` | `SaveMode="Replace"`, refused after a lossy read and onto a matched instance | done |
| Send only changed values | `modified_data` in `save` | `Update` sends the properties whose value differs from the one read or last saved in this session (`omkg.internal.ReadValueRecord`), and nothing when none differs | done |
| Delete | `delete` | `kgdelete` | done |
| Reverse (incoming) links | reverse properties, `with_reverse_properties` | `[instances, incomingLinks] = kgpull(...)`: a table of the instances that link to each requested instance (property, type, KG IRI, space) | done as a table; the linking instances are not read, and openMINDS_MATLAB has no reverse properties (openMetadataInitiative/openMINDS_MATLAB#178 proposes a reverse-link index on `Collection`) |
| Run queries | `KGClient.query`, `use_stored_query` | `kgquery`: stored query by identifier, or a specification as JSON text; filter parameters, stage, spaces, paging | done |
| Store queries | `KGClient.store_query`, `retrieve_query` | `kgsavequery(query, Identifier=, Space=)` returns the KG IRI; `kgquery` runs the stored query by it | done; a stored query is replaced by identifier, by deleting it and storing the new one, not looked up by its label as fairgraph does |
| Generated queries | `generate_query` | the queries `kgsave` and `kglist` run (`omkg.internal.kg.buildExistenceQuery`, `buildFilterQuery`) | not in v1 (D8, #11): no public function returns a query for a type to edit or store; `kgquery` takes a written specification |
| Release, unrelease, status | `KGClient.release`, `unrelease`, `is_released` | `omkg.curation.release`, `omkg.curation.unrelease`, `omkg.curation.releaseStatus` (the status as text, not a logical) | done |
| Spaces | `KGClient.spaces`, `configure_space`, `move_to_space` | `kgspaces()`, a table of names and permissions; `omkg.curation.move(target, space)`; the JSON space table picks the space of a new instance (`Space="auto"`) | done for listing and moving; `configure_space` is not added: kg-core marks the space specification and type assignment endpoints `@Admin`, and fairgraph calls them through its admin client. Seeding the space table from the KG is #19 |
| Download files | `DatasetVersion.download`, `File.download`, `accept_terms_of_use` | `omkg.downloadDatasetFiles(target, folder)`: the files of the repository's data-proxy bucket, resumable, or placeholders with `Virtual=true` | done for dataset versions; `Files` selects files by wildcard patterns; no terms-of-use prompt (fairgraph's is a question it asks itself, which the data-proxy does not check for public data) |
| Retries | `retry_on_connection_error` with backoff | the EBRAINS-MATLAB clients: a read is sent again after a 429, 502, 503 or 504 response or a timeout, a PUT or DELETE after a 429 or 503, up to `MaxRetries` times (default 3) with a delay of `RetryDelay` seconds (default 1) that doubles each time | done in EBRAINS-MATLAB; a POST, such as creating an instance, is not sent again |
| Activity log, dry run | `ActivityLog` in `save` | `[ids, log] = kgsave(...)`: one row per instance written, with its payload; `DryRun=true` | done; an Update with nothing to send is logged as `"unchanged"` |
| Read into a collection, write from one | `fairgraph/collection.py` | `openminds.Collection.fromStore(omkg.KGMetadataStore(...))`, `collection.save()` | done |

### Release status per call

fairgraph has no session-wide stage either: each read takes `release_status`, defaulting to `"released"`. kg-sync takes `Stage` per call too, and does not add the read and curation modes #52 proposes, because the problems #52 lists are handled per call:

- `kgpull` reads the draft first, then the released version (`Stage` default `["IN_PROGRESS", "RELEASED"]`). A pull, edit and save starts from the latest edits, and a user who cannot read the draft gets the released version.
- `omkg.internal.KGResolver`, the resolver openMINDS_MATLAB calls for links, resolves with `kgpull` and its default `Stage`, so lazily resolved links use the same stages as `kgpull`.
- `kgsave` with `Update` sends only the properties changed since the read, so saving back a released copy does not revert draft values of other properties. This is fairgraph's approach (`modified_data`). The read mode of #52 blocked `kgsave` and `kgdelete` to prevent exactly that revert, so it is not added.

## Decisions

- **D4, read stage.** `kgpull` and the store read `["IN_PROGRESS", "RELEASED"]` by default, so a pull, edit and save starts from the latest edits. `kglist` and `kgquery` read one stage, `"RELEASED"`.
- **D5, what Update sends.** Only the properties changed since the instance was read or last saved in this session; an instance with no change is not sent and is logged as `"unchanged"` (a row is kept so the log lists every instance the save reached). With no record, every set property is sent.
- **D6, EBRAINS-MATLAB.** What kg-sync needs from the KG and the data-proxy is added to EBRAINS-MATLAB by pull requests that its maintainer merges: unrelease, listing across spaces, retries, storing queries and listing spaces. `requirements.txt` installs EBRAINS-MATLAB from `main` until a release holds them.
- **D7, curation namespace.** The functions that change an instance's release status or space are in `omkg.curation`; the top level holds the `kg` functions that read and write instances. Other functions, such as `omkg.downloadDatasetFiles` and `omkg.downloadControlledInstances`, are in `omkg`.
- **D8, not in v1.** fairgraph's `"any"` stage and generated queries (#11) are not in v1. `kglist`, `kgcount` and `kgquery` take one `Stage` per call; `kgquery` runs a stored query or a query specification the user writes.
- **D9, downloading dataset files.** `omkg.downloadDatasetFiles(datasetVersion, folder)` downloads every file by default; `Virtual=true` creates empty placeholders instead. fairgraph downloads one zip archive from `data.kg.ebrains.eu`; `omkg.downloadDatasetFiles` syncs the files from the data-proxy, so an interrupted download continues and a second run fetches only what changed.
- **D10, file selection.** `Files` takes wildcard patterns (`*`, `?`, `**`, with the rules of EBRAINS-MATLAB's `Exclude`), not regular expressions. Regular expressions can be added if there is demand for them.
- **D11, name of the file download.** The function that downloads the files of a dataset version is `omkg.downloadDatasetFiles`, not a `kg` function: the files come from the data-proxy, and the KG is read only for the location of the repository, so a `kg` name would suggest it reads from the KG like `kgpull`. It is in the `omkg` namespace so that a generic name does not take a place at the top level of the MATLAB path.

## Open questions

1. **Speed.** About 33 to 36 ms per node in `kgpull` and `kglist`, mostly in openMINDS_MATLAB instance construction. Candidates: fewer objects per reference, cheaper `fromStruct` and listener setup.
2. **Embedded where a link is expected, and the reverse** (limitations 6 and 7 of the real-document survey). `kgsave` keeps both as they are in the KG: an object embedded in a link property is written back embedded, and a link in an embedded property is left out of an `Update` with the warning `OMKG:kgsave:EmbeddedValueIsLink`. Neither is corrected.
3. **`omkg.downloadControlledInstances` covers controlled-term types only**, while library instances include licenses and atlas versions; its help still mentions the removed identity preference.
4. **`DroppedValueLog`, `ReadValueRecord` and `EmbeddedObjectRecord` are per MATLAB session.** An instance pulled in another session and saved with `Replace` is not checked, an `Update` of it sends every set property, and an object embedded in one of its link properties is saved as a link.
