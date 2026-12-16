function node = simplifyNode(node)
% simplifyNode - Give a Knowledge Graph node the field names openMINDS uses
%
% Syntax:
%   node = omkg.internal.kg.simplifyNode(node)
%
% Input Arguments:
%   node - One node as the KG API client returns it (a struct decoded by
%       jsondecode), or a cell array or struct array of such nodes.
%
% Output Arguments:
%   node - The same node(s) with three changes, applied at every level of
%       embedding:
%       1. JSON-LD keywords are named at_id and at_type (jsondecode names
%          them x_id and x_type).
%       2. The openMINDS vocabulary prefix is removed from property names,
%          so "https___openminds_om_i_org_props_name" becomes "name". Both
%          the v4 prefix and the v3 prefix (openminds.ebrains.eu/vocab/) are
%          removed, because the KG holds nodes written with either.
%       3. Fields the KG adds for its own bookkeeping are removed: every
%          field in the core.kg.ebrains.eu namespace (space, revision,
%          release dates, user) and schema.org identifier.
%
%   Calling it on a node that is already simplified changes nothing.

    if iscell(node)
        node = cellfun(@omkg.internal.kg.simplifyNode, node, 'UniformOutput', false);
        return
    end

    if ~isstruct(node)
        return % A literal value: text, a number, a logical
    end

    if ~isscalar(node)
        % A list of embedded nodes or links that share their fields. Each
        % element is simplified on its own, then they are put back together
        % in the shape they arrived in.
        elements = arrayfun(@omkg.internal.kg.simplifyNode, node, 'UniformOutput', false);
        node = reshape([elements{:}], size(node));
        return
    end

    fieldNames = string(fieldnames(node));
    fieldValues = struct2cell(node);

    isBookkeeping = startsWith(fieldNames, "https___core_kg_ebrains") ...
        | startsWith(fieldNames, "http___schema_org_identifier");
    fieldNames = fieldNames(~isBookkeeping);
    fieldValues = fieldValues(~isBookkeeping);

    fieldNames(fieldNames == "x_id") = "at_id";
    fieldNames(fieldNames == "x_type") = "at_type";
    fieldNames = erase(fieldNames, [ ...
        "https___openminds_om_i_org_props_", ...  % openMINDS v4 and above
        "https___openminds_ebrains_eu_vocab_"]);  % openMINDS v3 and below

    fieldValues = cellfun(@omkg.internal.kg.simplifyNode, fieldValues, 'UniformOutput', false);
    node = cell2struct(fieldValues, cellstr(fieldNames), 1);
end
