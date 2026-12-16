function release(target, options)
% release - Release instances in the EBRAINS Knowledge Graph
%
% Syntax:
%   omkg.curation.release(target)
%   omkg.curation.release(target, Name, Value)
%
% Description:
%   Releases each instance: its current version becomes the version that
%   reads in stage "RELEASED" return. An instance that is released already
%   is released again with its current version. Only the given instances
%   are released; instances they link to keep their own release status.
%   Releasing needs release rights in the instance's space.
%
%   The instances are released one request each, in order. After an
%   error, the instances before the failed one stay released.
%
% Input Arguments:
%   target - Instances to release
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
%   EBRAINS:KG_API:releaseInstance:<status> - The KG refused a release,
%       for example NotFound for an unknown identifier or Forbidden without
%       release rights.
%
% Example:
%   dataset = kgpull(datasetIdentifier);
%   omkg.curation.release(dataset)
%   omkg.curation.releaseStatus(dataset)   % "RELEASED"
%
% See also: omkg.curation.unrelease, omkg.curation.releaseStatus, omkg.curation.move, kgpull, kgsave, kgdelete

    arguments
        target {omkg.internal.validator.mustBeInstanceOrIdentifier}
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
    end

    omkg.internal.checkEnvironment()

    uuids = omkg.internal.util.getTargetUUIDs(target);
    for uuid = reshape(uuids, 1, [])
        options.Client.releaseInstance(uuid, Server=options.Server);
    end
end
