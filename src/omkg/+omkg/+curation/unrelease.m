function unrelease(target, options)
% unrelease - Withdraw the released version of instances in the EBRAINS Knowledge Graph
%
% Syntax:
%   omkg.curation.unrelease(target)
%   omkg.curation.unrelease(target, Name, Value)
%
% Description:
%   Removes the released version of each instance. The instance stays in
%   its space as a draft (stage "IN_PROGRESS") and can be released again
%   with omkg.curation.release. Only the given instances are unreleased; instances
%   they link to keep their own release status. The KG refuses to delete
%   or move a released instance, so unrelease it first.
%
%   The instances are unreleased one request each, in order. An instance
%   that is not released is skipped: the KG refuses to unrelease it, and
%   its release status is then read to tell it from a failure. When the KG
%   refuses an instance that is released, the others are still
%   unreleased, and the error at the end lists the instances that failed,
%   so the same call can be run again.
%
% Input Arguments:
%   target - Instances to unrelease
%       Type: openMINDS instances with KG identifiers (an openminds.Node
%       array, or a cell array of instances as kgpull returns for mixed
%       types), or KG identifiers (UUIDs or KG IRIs) as a string array
%
% Name-Value Arguments:
%   Server - KG server. Default: the "DefaultServer" preference.
%
%   Client - KG API client. Default: a new InstancesClient. Tests pass a
%       mock client here.
%
% Errors:
%   OMKG:curation:UnreleaseFailed - The KG refused to unrelease one or
%       more released instances, or one could not be found. The message
%       lists each one with the KG's error; ME.cause holds those errors,
%       in the same order. Every other instance is unreleased.
%
% Example:
%   omkg.curation.unrelease(dataset)
%   omkg.curation.releaseStatus(dataset)   % "UNRELEASED"
%   kgdelete(dataset)
%
% See also: omkg.curation.release, omkg.curation.releaseStatus, kgdelete

    arguments
        target {omkg.internal.validator.mustBeInstanceOrIdentifier}
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
    end

    omkg.internal.checkEnvironment()

    uuids = reshape(omkg.internal.util.getTargetUUIDs(target), 1, []);
    failedUUIDs = strings(1, 0);
    causes = {};
    for uuid = uuids
        try
            options.Client.unreleaseInstance(uuid, Server=options.Server);
        catch cause
            if ~isUnreleased(uuid, options)
                failedUUIDs(end+1) = uuid; %#ok<AGROW>
                causes{end+1} = cause; %#ok<AGROW>
            end
        end
    end

    if ~isempty(failedUUIDs)
        throwUnreleaseFailed(failedUUIDs, causes, numel(uuids))
    end
end

function tf = isUnreleased(uuid, options)
% isUnreleased - Whether the KG reports the instance as not released
%
%   The KG answers BadRequest to an unrelease of an instance that is not
%   released. Any error reading the status, such as NotFound, means the
%   unrelease failed.
    try
        status = string(options.Client.getReleaseStatus(uuid, Server=options.Server));
    catch
        tf = false;
        return
    end
    tf = status == "UNRELEASED";
end

function throwUnreleaseFailed(failedUUIDs, causes, numInstances)
% throwUnreleaseFailed - Raise one error that lists the failed instances
    lines = compose("  %s: %s", failedUUIDs', ...
        string(cellfun(@(cause) cause.message, causes, UniformOutput=false))');
    ME = MException("OMKG:curation:UnreleaseFailed", ...
        "%d of %d instances could not be unreleased; the others are unreleased. " + ...
        "Run the same call again once the cause is fixed:\n%s", ...
        numel(failedUUIDs), numInstances, strjoin(lines, newline));
    for i = 1:numel(causes)
        ME = ME.addCause(causes{i});
    end
    throw(ME)
end
