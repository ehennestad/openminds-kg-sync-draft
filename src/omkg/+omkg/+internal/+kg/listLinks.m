function [linkIRIs, controlledLinkIRIs] = listLinks(kgNodes)
% listLinks - The KG instances that simplified KG nodes link to
%
% Syntax:
%   [linkIRIs, controlledLinkIRIs] = omkg.internal.kg.listLinks(kgNodes)
%
% Input Arguments:
%   kgNodes - Row cell array of nodes simplified by omkg.internal.kg.simplifyNode
%
% Output Arguments:
%   linkIRIs - Every KG instance IRI the nodes link to, including the
%       links held by their embedded nodes, without duplicates.
%   controlledLinkIRIs - The subset of linkIRIs that sit on a property
%       that accepts a controlled term, so may be links to a controlled
%       instance. The unit of a quantitative value, held by an embedded
%       node, is an example.
%
% Links to IRIs that are not KG instances (openMINDS instances, DOIs) are
% not listed: there is nothing to download from the KG for them.

    linkIRIs = string.empty(1, 0);
    controlledLinkIRIs = string.empty(1, 0);

    for i = 1:numel(kgNodes)
        [nodeLinks, nodeControlledLinks] = listNodeLinks(kgNodes{i});
        linkIRIs = [linkIRIs, nodeLinks]; %#ok<AGROW>
        controlledLinkIRIs = [controlledLinkIRIs, nodeControlledLinks]; %#ok<AGROW>
    end

    linkIRIs = unique(linkIRIs, 'stable');
    controlledLinkIRIs = unique(controlledLinkIRIs, 'stable');
end

function [linkIRIs, controlledLinkIRIs] = listNodeLinks(node)
    linkIRIs = string.empty(1, 0);
    controlledLinkIRIs = string.empty(1, 0);

    if ~isstruct(node) || ~isscalar(node) || ~isfield(node, 'at_type')
        return
    end
    try
        type = openminds.enum.Types.fromAtType(string(node.at_type));
    catch
        return % A type openMINDS does not have; the deserializer reports it
    end
    if ~isscalar(type)
        return
    end
    metaType = openminds.introspection.fromClassName(type.ClassName);

    fieldNames = reshape(string(fieldnames(node)), 1, []);
    propertyNames = metaType.getPropertyNamesFromFieldNames(fieldNames);

    for i = 1:numel(fieldNames)
        if ~ismember(propertyNames(i), metaType.PropertyNames)
            continue
        end
        items = listItems(node.(fieldNames(i)));

        acceptsControlledTerm = metaType.isPropertyWithLinkedType(propertyNames(i)) ...
            && any(startsWith(metaType.listLinkedTypesForProperty(propertyNames(i)), ...
                "openminds.controlledterms."));

        for j = 1:numel(items)
            item = items{j};
            if ~isstruct(item) || ~isscalar(item)
                continue
            end
            if isfield(item, 'at_id') && ~isfield(item, 'at_type')
                iri = string(item.at_id);
                if startsWith(iri, omkg.constants.KgInstanceIRIPrefix + "/")
                    linkIRIs(end+1) = iri; %#ok<AGROW>
                    if acceptsControlledTerm
                        controlledLinkIRIs(end+1) = iri; %#ok<AGROW>
                    end
                end
            elseif isfield(item, 'at_type')
                [embeddedLinks, embeddedControlledLinks] = listNodeLinks(item);
                linkIRIs = [linkIRIs, embeddedLinks]; %#ok<AGROW>
                controlledLinkIRIs = [controlledLinkIRIs, embeddedControlledLinks]; %#ok<AGROW>
            end
        end
    end
end

function items = listItems(value)
    if iscell(value)
        items = reshape(value, 1, []);
    elseif isstruct(value)
        items = reshape(num2cell(value), 1, []);
    else
        items = {};
    end
end
