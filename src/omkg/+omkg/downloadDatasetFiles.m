function actions = downloadDatasetFiles(target, folder, options)
% downloadDatasetFiles - Download the files of a dataset version from the EBRAINS data-proxy
%
% Syntax:
%   omkg.downloadDatasetFiles(datasetVersion, folder)
%   omkg.downloadDatasetFiles(___, Name, Value)
%   actions = omkg.downloadDatasetFiles(___)
%
% Description:
%   Reads the file repository of a dataset version from the KG and
%   downloads its files from the EBRAINS data-proxy into folder, with the
%   folders of the repository below it. Files that folder already holds
%   unchanged are not downloaded again, so running omkg.downloadDatasetFiles again after
%   an interruption continues where it stopped
%   (ebrains.bucket.sync.fromBucket does the transfer).
%
%   With Virtual=true, omkg.downloadDatasetFiles instead creates an empty placeholder file
%   for every file of the repository, a virtual bucket
%   (ebrains.bucket.createVirtualBucket), and downloads nothing.
%
%   With Files, only the files whose path in the repository matches one
%   of the wildcard patterns are downloaded. In a folder that Virtual=true
%   filled, such a download replaces the matching placeholders and leaves
%   the others.
%
%   A dataset can be given instead of a dataset version when it has one
%   version. For a dataset with several versions, omkg.downloadDatasetFiles raises an
%   error that lists them.
%
%   The repository IRI must be a data-proxy bucket
%   (https://data-proxy.ebrains.eu/api/v1/buckets/...) or a container of
%   the CSCS object store (https://object.cscs.ch/v1/AUTH_...), which the
%   data-proxy serves as a bucket. Public buckets are read without logging
%   in. The data-proxy of the current EBRAINS environment is used (see
%   ebrains.useEnvironment), whatever Server is.
%
% Input Arguments:
%   target - The dataset version to download, or a dataset with one version
%       Type: openminds.core.DatasetVersion or openminds.core.Dataset with
%       a KG identifier, or a KG identifier (UUID or KG IRI) as a string
%   folder - Local folder to download into. It is created if it does not
%       exist.
%       Type: string scalar
%
% Name-Value Arguments:
%   Files - Wildcard patterns of the files to download, matched against
%       each file's path in the repository. A pattern with no "/", or with
%       "/" only at its end, matches a file or folder name at any depth
%       ("*.nwb", "*_ephys*", "sub-01/"); a pattern with "/" at its start
%       or inside it matches from the root of the repository ("sub-01/*",
%       "/sub-01"). "*" and "?" do not match "/", and a folder that
%       matches is taken with everything in it. The rules are those of
%       ebrains.bucket.sync.internal.matchesPatterns. Not with
%       Virtual=true, which creates a placeholder for every file.
%       Type: string array. Default: empty, every file.
%
%   Virtual - Create empty placeholder files instead of downloading
%       Type: logical. Default: false
%
%   DryRun - List the files a download would fetch, and download nothing.
%       Not with Virtual=true.
%       Type: logical. Default: false
%
%   Server - KG server to read the dataset version from
%       Type: ebrains.kg.enum.KGServer
%       Default: the "DefaultServer" preference.
%
%   Client - KG API client
%       Type: ebrains.kg.api.InstancesClient
%       Default: a new InstancesClient. Tests pass a mock client here.
%
%   BucketClient - Data-proxy API client
%       Type: ebrains.bucket.api.BucketsClient
%       Default: a new BucketsClient. Tests pass a stub client here.
%
% Output Arguments:
%   actions - One row per file and what was done with it, as
%       ebrains.bucket.sync.fromBucket returns it: Path, Action
%       ("download", "none", or "delete" for the placeholder of a file the
%       bucket no longer holds), Reason, Bytes, Status and Message. Not
%       returned with Virtual=true.
%       Type: table
%
% Errors:
%   OMKG:downloadDatasetFiles:UnsupportedType - target is neither a dataset version
%       nor a dataset.
%   OMKG:downloadDatasetFiles:SeveralVersions - target is a dataset with several
%       versions; the message lists them.
%   OMKG:downloadDatasetFiles:NoVersion - target is a dataset with no version.
%   OMKG:downloadDatasetFiles:NoRepository - The dataset version has no file
%       repository, or it could not be read.
%   OMKG:downloadDatasetFiles:UnsupportedRepository - The repository IRI is neither a
%       data-proxy bucket nor a CSCS object store container.
%   OMKG:downloadDatasetFiles:DryRunWithVirtual, OMKG:downloadDatasetFiles:NoActionsForVirtual,
%   OMKG:downloadDatasetFiles:FilesWithVirtual - DryRun, the actions output or Files
%       was given with Virtual=true.
%
% Examples:
%   % See what would be downloaded, then download it
%   omkg.downloadDatasetFiles(datasetVersionId, "data", DryRun=true);
%   omkg.downloadDatasetFiles(datasetVersionId, "data")
%
%   % Browse the files without downloading them
%   omkg.downloadDatasetFiles(datasetVersionId, "data", Virtual=true)
%
%   % Download only some of the files
%   omkg.downloadDatasetFiles(datasetVersionId, "data", Files="*.nwb")       % NWB files in every folder
%   omkg.downloadDatasetFiles(datasetVersionId, "data", Files="sub-01/*")    % the folder sub-01
%   omkg.downloadDatasetFiles(datasetVersionId, "data", Files="*_ephys*")    % names that hold "_ephys"
%
%   % Browse the files, then download the NWB files among them
%   omkg.downloadDatasetFiles(datasetVersionId, "data", Virtual=true)
%   omkg.downloadDatasetFiles(datasetVersionId, "data", Files="*.nwb")
%
% See also kgpull, ebrains.bucket.sync.fromBucket, ebrains.bucket.createVirtualBucket

    arguments
        target {mustBeNonempty, mustBeScalarOrEmpty, omkg.internal.validator.mustBeInstanceOrIdentifier}
        folder (1,1) string {mustBeNonzeroLengthText}
        options.Files string = string.empty
        options.Virtual (1,1) logical = false
        options.DryRun (1,1) logical = false
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
        options.BucketClient (1,1) ebrains.bucket.api.BucketsClient = ebrains.bucket.api.BucketsClient()
    end

    if options.Virtual && options.DryRun
        error("OMKG:downloadDatasetFiles:DryRunWithVirtual", ...
            "DryRun lists the files a download would fetch. Leave it out with Virtual=true.")
    end
    % Files="" selects every file, as no Files does
    if options.Virtual && any(strlength(options.Files) > 0)
        error("OMKG:downloadDatasetFiles:FilesWithVirtual", ...
            ['Virtual=true creates a placeholder for every file of the repository. Leave Files out, ', ...
            'and download the files you need into the same folder with Files and without Virtual.'])
    end
    if options.Virtual && nargout > 0
        error("OMKG:downloadDatasetFiles:NoActionsForVirtual", ...
            "omkg.downloadDatasetFiles returns the actions of a download only. Call it without an output with Virtual=true.")
    end

    omkg.internal.checkEnvironment()

    % Links are left unresolved: only the repository of the version is
    % read, by its own pull.
    pullOptions = {"NumLinksToResolve", 0, "Server", options.Server, "Client", options.Client};
    uuid = omkg.internal.util.getTargetUUIDs(target);
    instance = kgpull(uuid, pullOptions{:});

    if isa(instance, "openminds.core.Dataset")
        versionId = selectOnlyVersion(instance, pullOptions);
        instance = kgpull(versionId, pullOptions{:});
    end
    if ~isa(instance, "openminds.core.DatasetVersion")
        error("OMKG:downloadDatasetFiles:UnsupportedType", ...
            "omkg.downloadDatasetFiles downloads the files of a dataset version or a dataset, and ""%s"" is a %s.", ...
            uuid, class(instance))
    end

    if isempty(instance.repository)
        error("OMKG:downloadDatasetFiles:NoRepository", ...
            "The dataset version ""%s"" has no file repository.", instance.id)
    end
    repository = pullRepository(string(instance.repository.id), pullOptions);
    if ~isa(repository, "openminds.core.FileRepository") || isempty(repository.IRI) ...
            || repository.IRI == ""
        error("OMKG:downloadDatasetFiles:NoRepository", ...
            "The file repository ""%s"" of the dataset version ""%s"" could not be read from the KG.", ...
            instance.repository.id, instance.id)
    end
    [bucketName, prefix] = omkg.internal.util.parseRepositoryIRI(repository.IRI);

    if options.Virtual
        ebrains.bucket.createVirtualBucket(bucketName, folder, Prefix=prefix, ...
            Client=options.BucketClient)
    else
        actions = ebrains.bucket.sync.fromBucket(bucketName, folder, Prefix=prefix, ...
            Include=options.Files, DryRun=options.DryRun, Client=options.BucketClient);
        if nargout == 0
            clear actions
        end
    end
end

function repository = pullRepository(repositoryId, pullOptions)
% pullRepository - The file repository, or [] when the KG returns it in no stage
    try
        repository = kgpull(repositoryId, pullOptions{:});
    catch ME
        if ME.identifier ~= "OMKG:kgpull:NothingRead"
            rethrow(ME)
        end
        repository = [];
    end
end

function versionId = selectOnlyVersion(dataset, pullOptions)
% selectOnlyVersion - KG IRI of the one version of a dataset, or an error that lists its versions
%
%   The versions are pulled, for their version identifiers, only when
%   there are several to list.
    versions = dataset.hasVersion;
    if isempty(versions)
        error("OMKG:downloadDatasetFiles:NoVersion", "The dataset ""%s"" has no version.", dataset.id)
    elseif isscalar(versions)
        versionId = string(versions.id);
        return
    end

    versions = kgpull(string({versions.id}), pullOptions{:});

    lines = strings(1, numel(versions));
    for i = 1:numel(versions)
        label = string(versions(i).versionIdentifier);
        if strlength(label) == 0
            label = "(version identifier not read)";
        end
        lines(i) = sprintf("  %s  %s", label, versions(i).id);
    end
    error("OMKG:downloadDatasetFiles:SeveralVersions", ...
        "The dataset ""%s"" has %d versions. Give the version to download:\n%s", ...
        dataset.id, numel(versions), join(lines, newline))
end
