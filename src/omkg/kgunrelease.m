function kgunrelease(target, options)
% KGUNRELEASE Withdraw the released version of instances in the EBRAINS Knowledge Graph
%
% Syntax:
%   kgunrelease(target)
%   kgunrelease(target, Name, Value)
%
% Description:
%   Removes the released version of each instance. The instance stays in
%   its space as a draft (stage "IN_PROGRESS") and can be released again
%   with kgrelease. Only the given instances are unreleased; instances
%   they link to keep their own release status. The KG refuses to delete
%   or move a released instance, so unrelease it first.
%
%   The instances are unreleased one request each, in order. After an
%   error, the instances before the failed one stay unreleased.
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
%   EBRAINS:KG_API:unreleaseInstance:<status> - The KG refused an
%       unrelease, for example NotFound for an unknown identifier.
%
% Example:
%   kgunrelease(dataset)
%   kgreleasestatus(dataset)   % "UNRELEASED"
%   kgdelete(dataset)
%
% See also: kgrelease, kgreleasestatus, kgdelete

    arguments
        target {omkg.internal.validator.mustBeInstanceOrIdentifier}
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
    end

    omkg.internal.checkEnvironment()

    uuids = omkg.internal.util.getTargetUUIDs(target);
    for uuid = reshape(uuids, 1, [])
        options.Client.unreleaseInstance(uuid, Server=options.Server);
    end
end
