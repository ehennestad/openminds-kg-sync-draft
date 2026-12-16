function summary = benchmarkKgRecording(recordingFolder)
% benchmarkKgRecording - Time kglist and kgpull over a recording of real KG responses
%
%   summary = benchmarkKgRecording(recordingFolder) reads the recording in
%   recordingFolder (see omkg.test.helper.mock.RecordedKgClient) three
%   ways and returns how long each took and how much was read:
%
%     LoadSeconds   - Reading the recording into a RecordedKgClient
%     KglistSeconds - kglist once per recorded type, one page each
%     KgpullSeconds - kgpull of every recorded node in one call, until it
%                     returns or raises an error
%
%   summary also holds NumTypes, NumRecorded, KglistNumRead and
%   KgpullNumRead (nodes), KgpullError, the message of the error kgpull
%   raised ("" when it returned), and KglistUnread, a table of the nodes
%   kglist did not read with the reason for each. Times are wall-clock seconds
%   of a single run, after one warm-up call of kglist that loads the
%   classes. The library cache is a new, empty file for the run, so
%   library instances are read from the recording.
%
%   The tests folder of this repository must be on the path, for
%   RecordedKgClient.
%
%   Example:
%       summary = benchmarkKgRecording("/path/to/recording")

    arguments
        recordingFolder (1,1) string {mustBeFolder}
    end

    cacheFile = [tempname(), '.json'];
    omkg.internal.ControlledInstanceCache.instance('Reset', true, 'File', cacheFile);
    restoreCache = onCleanup(@() resetCache(cacheFile)); %#ok<NASGU>

    timer = tic;
    client = omkg.test.helper.mock.RecordedKgClient(recordingFolder);
    summary.LoadSeconds = toc(timer);

    % Warm-up: the first kglist call loads classes and resources.
    omkg.test.helper.listRecordedTypes(client);
    omkg.internal.ControlledInstanceCache.instance('Reset', true, 'File', cacheFile);

    timer = tic;
    kglistResults = omkg.test.helper.listRecordedTypes(client);
    summary.KglistSeconds = toc(timer);

    recordedIds = client.listNodeIdentifiers();
    backtraceState = warning('off', 'backtrace');
    restoreBacktrace = onCleanup(@() warning(backtraceState)); %#ok<NASGU>
    instances = {};
    summary.KgpullError = "";
    timer = tic;
    try
        evalc('instances = kgpull(recordedIds, Client=client);');
    catch ME
        summary.KgpullError = string(ME.message);
    end
    summary.KgpullSeconds = toc(timer);
    if ~iscell(instances)
        instances = num2cell(instances);
    end
    readIds = string(cellfun(@(instance) instance.id, instances, 'UniformOutput', false));

    summary.NumTypes = height(kglistResults);
    summary.NumRecorded = numel(recordedIds);
    summary.KglistNumRead = sum(kglistResults.NumRead);
    summary.KgpullNumRead = nnz(ismember(recordedIds, readIds));
    summary.KglistUnread = vertcat(kglistResults.Unread{:});
end

function resetCache(cacheFile)
    omkg.internal.ControlledInstanceCache.instance('Reset', true);
    if isfile(cacheFile)
        delete(cacheFile)
    end
end
