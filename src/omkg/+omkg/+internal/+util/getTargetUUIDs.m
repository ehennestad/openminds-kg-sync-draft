function uuids = getTargetUUIDs(target)
% getTargetUUIDs - KG UUIDs of the instances or identifiers given to a kg function
%
% Syntax:
%   uuids = omkg.internal.util.getTargetUUIDs(target)
%
% Input Arguments:
%   target - openMINDS instances with KG identifiers (an openminds.Node
%       array, or a cell array of instances as kgpull returns for mixed
%       types), or KG identifiers (UUIDs or KG IRIs) as a string array.
%       Validate it with omkg.internal.validator.mustBeInstanceOrIdentifier.
%
% Output Arguments:
%   uuids - One UUID per element of target, in the shape of target
%       Type: string array

    if isa(target, "openminds.Node")
        identifiers = arrayfun(@(instance) string(instance.id), target);
    elseif iscell(target)
        identifiers = cellfun(@(instance) string(instance.id), target);
    else
        identifiers = string(target);
    end

    uuids = arrayfun(@omkg.internal.util.getIdentifierUUID, identifiers);
end
