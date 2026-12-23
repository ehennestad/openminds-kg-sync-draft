function status = releaseStatus(target, options)
% releaseStatus - Release status of instances in the EBRAINS Knowledge Graph
%
% Syntax:
%   status = omkg.curation.releaseStatus(target)
%   status = omkg.curation.releaseStatus(target, Name, Value)
%
% Description:
%   Returns the release status of each instance itself, not of the
%   instances it links to. One request is sent per instance.
%
% Input Arguments:
%   target - Instances to look up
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
% Output Arguments:
%   status - Release status of each instance, in the shape of target
%       Type: string array, each element one of
%         "RELEASED"    - The current version is released.
%         "HAS_CHANGED" - Released, and changed since it was released.
%         "UNRELEASED"  - Never released, or unreleased.
%
% Errors:
%   EBRAINS:KG_API:getReleaseStatus:<status> - The KG refused a lookup,
%       for example NotFound for an unknown identifier.
%
% Example:
%   status = omkg.curation.releaseStatus(datasetIdentifier)
%
% See also: omkg.curation.release, omkg.curation.unrelease, kgpull

    arguments
        target {omkg.internal.validator.mustBeInstanceOrIdentifier}
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
    end

    omkg.internal.checkEnvironment()

    uuids = omkg.internal.util.getTargetUUIDs(target);
    status = strings(size(uuids));
    for i = 1:numel(uuids)
        status(i) = string(options.Client.getReleaseStatus(uuids(i), Server=options.Server));
    end
end
