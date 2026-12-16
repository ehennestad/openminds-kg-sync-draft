function results = listRecordedTypes(client)
% listRecordedTypes - List every recorded type with kglist and report what was read
%
%   results = omkg.test.helper.listRecordedTypes(client) calls kglist once
%   for each type that the recording of client (a RecordedKgClient) has a
%   list page for, and compares the instances it returns with the recorded
%   nodes, by KG identifier.
%
%   results is a table with one row per recorded type and the variables:
%     TypeName    - Short openMINDS type name, such as "Person"
%     NumRecorded - Number of distinct nodes recorded for the type
%     NumRead     - Number of those nodes kglist returned as instances
%     Seconds     - Time kglist took
%     Unread      - Table of the nodes not read, with the variables
%                   Identifier and Reason. The reason is the line that
%                   names the node in the warnings kglist raised, or the
%                   error kglist raised for the whole type.
%
%   The warnings are captured with evalc, so they are not shown.
%
%   See also omkg.test.helper.mock.RecordedKgClient

    arguments
        client (1,1) omkg.test.helper.mock.RecordedKgClient
    end

    typeNames = reshape(client.TypeNames, [], 1);
    numTypes = numel(typeNames);
    numRecorded = zeros(numTypes, 1);
    numRead = zeros(numTypes, 1);
    seconds = zeros(numTypes, 1);
    unread = cell(numTypes, 1);

    for i = 1:numTypes
        nodes = client.listInstances(typeNames(i));
        recordedIds = unique(string(cellfun(@(node) node.x_id, nodes, 'UniformOutput', false)));
        numRecorded(i) = numel(recordedIds);

        [readIds, warningText, seconds(i), errorMessage] = listType(typeNames(i), client);
        isRead = ismember(recordedIds, readIds);
        numRead(i) = nnz(isRead);

        missingIds = reshape(recordedIds(~isRead), [], 1);
        reasons = strings(size(missingIds));
        for j = 1:numel(missingIds)
            reasons(j) = reasonFor(missingIds(j), warningText, errorMessage);
        end
        unread{i} = table(missingIds, reasons, 'VariableNames', ["Identifier", "Reason"]);
    end

    results = table(typeNames, numRecorded, numRead, seconds, unread, ...
        'VariableNames', ["TypeName", "NumRecorded", "NumRead", "Seconds", "Unread"]);
end

function [readIds, warningText, seconds, errorMessage] = listType(typeName, client)
% listType - List one type, keeping the warnings as text
    readIds = string.empty(0, 1);
    errorMessage = "";
    instances = [];

    backtraceState = warning('off', 'backtrace');
    restoreBacktrace = onCleanup(@() warning(backtraceState)); %#ok<NASGU>

    timer = tic;
    try
        type = openminds.enum.Types(typeName);
        % evalc runs in this workspace and returns what was printed, which
        % is where the warnings of kglist go.
        warningText = string(evalc('instances = kglist(type, Space="any", Client=client);'));
    catch ME
        warningText = "";
        errorMessage = string(ME.message);
    end
    seconds = toc(timer);

    if ~isempty(instances)
        readIds = reshape(string({instances.id}), [], 1);
    end
end

function reason = reasonFor(identifier, warningText, errorMessage)
% reasonFor - The warning line that names a node, or the error for the type
    if errorMessage ~= ""
        reason = errorMessage;
        return
    end
    lines = strtrim(splitlines(warningText));
    prefix = identifier + ":";
    match = lines(startsWith(lines, prefix));
    if isempty(match)
        reason = "not returned, and named in no warning";
    else
        reason = strtrim(extractAfter(match(1), strlength(prefix)));
    end
end
