function incomingLinks = readIncomingLinks(kgNodes)
% readIncomingLinks - Table of the links to KG nodes from other KG instances
%
% Syntax:
%   incomingLinks = omkg.internal.kg.readIncomingLinks(kgNodes)
%
% Description:
%   Reads the incoming links the KG returns with a node when it is asked
%   for them (returnIncomingLinks). The KG puts them in the field
%   https://core.kg.ebrains.eu/vocab/meta/incomingLinks of the node,
%   grouped by the property that holds the link and then by the type of
%   the linking instance; each group lists one page of the linking
%   instances ("data", each with "@id" and its space) and how many there
%   are in all ("total"). A group with more linking instances than it
%   lists is reported in a warning.
%
% Input Arguments:
%   kgNodes - Row cell array of KG nodes as the API client returns them
%       (decoded by jsondecode, so "@id" is the field x_id)
%
% Output Arguments:
%   incomingLinks - Table with one row per link: Target (KG IRI of the
%       node linked to), Property (the openMINDS property that holds the
%       link, such as "studiedSpecimen"), SourceType (openMINDS type name
%       of the linking instance), Source (its KG IRI) and Space (its KG
%       space)

    incomingLinks = table('Size', [0, 5], ...
        'VariableTypes', ["string", "string", "string", "string", "string"], ...
        'VariableNames', ["Target", "Property", "SourceType", "Source", "Space"]);
    truncated = strings(1, 0);

    for iNode = 1:numel(kgNodes)
        node = kgNodes{iNode};
        if ~isfield(node, IncomingLinksField)
            continue
        end
        target = string(node.x_id);
        byProperty = node.(IncomingLinksField);
        for propertyField = reshape(string(fieldnames(byProperty)), 1, [])
            byType = byProperty.(propertyField);
            for typeField = reshape(string(fieldnames(byType)), 1, [])
                group = byType.(typeField);
                sources = listSources(group);
                numSources = numel(sources);
                for iSource = 1:numSources
                    incomingLinks(end+1, :) = {target, lastName(propertyField), ...
                        lastName(typeField), string(sources{iSource}.x_id), ...
                        sourceSpace(sources{iSource})}; %#ok<AGROW>
                end
                if isfield(group, 'total') && group.total > numSources
                    truncated(end+1) = sprintf('  %s: %d of %d links in "%s" from %s', ...
                        target, numSources, group.total, lastName(propertyField), ...
                        lastName(typeField)); %#ok<AGROW>
                end
            end
        end
    end

    if ~isempty(truncated)
        warning('OMKG:kgpull:IncomingLinksTruncated', ...
            'The KG listed only some of the incoming links of these instances:\n%s', ...
            strjoin(truncated, newline))
    end
end

function name = IncomingLinksField()
% IncomingLinksField - The incoming links field, as jsondecode names it
    name = matlab.lang.makeValidName("https://core.kg.ebrains.eu/vocab/meta/incomingLinks");
end

function sources = listSources(group)
% listSources - The linking instances of one group, as a row cell array
    sources = {};
    if ~isfield(group, 'data') || isempty(group.data)
        return
    end
    sources = group.data;
    if ~iscell(sources)
        sources = num2cell(sources);
    end
    sources = reshape(sources, 1, []);
end

function space = sourceSpace(source)
% sourceSpace - The space of a linking instance, or "" when not given
    spaceField = matlab.lang.makeValidName("https://core.kg.ebrains.eu/vocab/meta/space");
    space = "";
    if isfield(source, spaceField)
        space = string(source.(spaceField));
    end
end

function name = lastName(field)
% lastName - The last segment of an IRI that jsondecode turned into a field name
%
%   jsondecode replaces each character that cannot be part of a field
%   name, such as "/" and ".", with "_". openMINDS property and type names
%   hold no "_", so the text after the last "_" is the name.
    name = extractAfter(field, asManyOfPattern(wildcardPattern + "_"));
end
