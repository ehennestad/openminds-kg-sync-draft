function move(target, space, options)
% move - Move instances to another space in the EBRAINS Knowledge Graph
%
% Syntax:
%   omkg.curation.move(target, space)
%   omkg.curation.move(target, space, Name, Value)
%
% Description:
%   Moves each instance to the given KG space. The instance keeps its KG
%   identifier, so local instances and links to it stay valid. Only the
%   given instances are moved; instances they link to stay where they
%   are. The KG checks the right to create instances in the target space
%   and asks for no release rights, so a provider can move their own
%   drafts, for example from "myspace" to a collab space.
%
%   A released instance cannot be moved: the KG refuses it with status
%   409 (Conflict) as long as the instance has a released version. Move
%   it before releasing it, or unrelease it first.
%
%   The instances are moved one request each, in order. After an error,
%   the instances before the failed one stay moved.
%
% Input Arguments:
%   target - Instances to move
%       Type: openMINDS instances with KG identifiers (an openminds.Node
%       array, or a cell array of instances as kgpull returns for mixed
%       types), or KG identifiers (UUIDs or KG IRIs) as a string array
%
%   space - Name of the KG space to move the instances to, such as
%       "collab-my-collab". "myspace" is the user's private space.
%       Type: string
%
% Name-Value Arguments:
%   Server - KG server. Default: the "DefaultServer" preference.
%
%   Client - KG API client. Default: a new InstancesClient. Tests pass a
%       mock client here.
%
% Errors:
%   EBRAINS:KG_API:moveInstance:<status> - The KG refused a move:
%       Conflict for a released instance, NotFound for an unknown
%       identifier, Forbidden without the right to create instances in
%       the target space.
%
% Example:
%   person = kgpull(personIdentifier);
%   omkg.curation.move(person, "collab-my-collab")
%
% See also: kgspaces, kgsave, omkg.curation.release, kgdelete

    arguments
        target {omkg.internal.validator.mustBeInstanceOrIdentifier}
        space (1,1) string {mustBeNonzeroLengthText}
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client ebrains.kg.api.InstancesClient = ebrains.kg.api.InstancesClient()
    end

    omkg.internal.checkEnvironment()

    uuids = omkg.internal.util.getTargetUUIDs(target);
    for uuid = reshape(uuids, 1, [])
        options.Client.moveInstance(uuid, space, Server=options.Server);
    end
end
