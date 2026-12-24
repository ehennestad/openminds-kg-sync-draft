function spaces = kgspaces(options)
% KGSPACES List the EBRAINS Knowledge Graph spaces the user can read
%
% Syntax:
%   spaces = kgspaces()
%   spaces = kgspaces(Name=Value)
%
% Description:
%   Returns the KG spaces the user can read, with the user's permissions
%   in each. The spaces are listed with SpacesClient.listSpaces, 100 per
%   request, until a request returns none.
%
% Name-Value Arguments:
%   Server - KG server. Default: the "DefaultServer" preference.
%
%   Client - KG space API client. Default: a new SpacesClient. Tests pass
%       a mock client here.
%
% Output Arguments:
%   spaces - One row per space, in the order the KG lists them
%       Type: table with variables
%         Name - Space name, as kgsave, kglist and omkg.curation.move take it
%             (string)
%         Permissions - The user's permissions in the space, such as
%             "READ", "CREATE" or "RELEASE" (cell array of string arrays)
%
% Example:
%   spaces = kgspaces();
%   canCreate = cellfun(@(p) any(p == "CREATE"), spaces.Permissions);
%   spaces.Name(canCreate)
%
% See also: omkg.curation.move, kglist, kgsave

    arguments
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client (1,1) ebrains.kg.api.SpacesClient = ebrains.kg.api.SpacesClient()
    end

    PAGE_SIZE = 100;
    % jsondecode names a field after a JSON key with
    % matlab.lang.makeValidName.
    NAME_FIELD = "http___schema_org_name";
    PERMISSIONS_FIELD = "https___core_kg_ebrains_eu_vocab_meta_permissions";

    entries = {};
    while true
        page = options.Client.listSpaces(permissions=true, from=numel(entries), ...
            size=PAGE_SIZE, Server=options.Server);
        if isempty(page)
            break
        end
        if ~iscell(page)
            page = num2cell(page);
        end
        entries = [entries, reshape(page, 1, [])]; %#ok<AGROW> the number of pages is not known
    end

    names = string(cellfun(@(entry) char(entry.(NAME_FIELD)), entries, 'UniformOutput', false));
    permissions = cellfun(@(entry) readPermissions(entry, PERMISSIONS_FIELD), entries, ...
        'UniformOutput', false);
    spaces = table(reshape(names, [], 1), reshape(permissions, [], 1), ...
        'VariableNames', ["Name", "Permissions"]);
end

function permissions = readPermissions(entry, fieldName)
% readPermissions - The permissions of one space as a row string array
    if isfield(entry, fieldName)
        permissions = reshape(string(entry.(fieldName)), 1, []);
    else
        permissions = string.empty(1, 0);
    end
end
