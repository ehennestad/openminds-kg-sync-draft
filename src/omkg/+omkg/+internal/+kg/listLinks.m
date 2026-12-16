function [linkIRIs, libraryLinkIRIs] = listLinks(kgNodes)
% listLinks - The KG instances that simplified KG nodes link to
%
% Syntax:
%   [linkIRIs, libraryLinkIRIs] = omkg.internal.kg.listLinks(kgNodes)
%
% Input Arguments:
%   kgNodes - Row cell array of nodes simplified by omkg.internal.kg.simplifyNode
%
% Output Arguments:
%   linkIRIs - Every KG instance IRI the nodes link to, including the
%       links held by their embedded nodes, without duplicates.
%   libraryLinkIRIs - The subset of linkIRIs that sit on a property that
%       accepts a type with instances in the openMINDS instance library,
%       so may be links to a library instance. The library holds
%       controlled terms, such as a species or a unit, and instances of
%       other types, such as licenses, brain atlas versions and
%       parcellation entity versions.
%
% Links to IRIs that are not KG instances (openMINDS instances, DOIs) are
% not listed: there is nothing to download from the KG for them.

    linkIRIs = string.empty(1, 0);
    libraryLinkIRIs = string.empty(1, 0);
    libraryTypeNames = listLibraryTypeNames();

    for i = 1:numel(kgNodes)
        [nodeLinks, nodeLibraryLinks] = listNodeLinks(kgNodes{i}, libraryTypeNames);
        linkIRIs = [linkIRIs, nodeLinks]; %#ok<AGROW>
        libraryLinkIRIs = [libraryLinkIRIs, nodeLibraryLinks]; %#ok<AGROW>
    end

    linkIRIs = unique(linkIRIs, 'stable');
    libraryLinkIRIs = unique(libraryLinkIRIs, 'stable');
end

function [linkIRIs, libraryLinkIRIs] = listNodeLinks(node, libraryTypeNames)
    linkIRIs = string.empty(1, 0);
    libraryLinkIRIs = string.empty(1, 0);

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

        acceptsLibraryType = metaType.isPropertyWithLinkedType(propertyNames(i)) ...
            && any(ismember(shortTypeNames(metaType.listLinkedTypesForProperty(propertyNames(i))), ...
                libraryTypeNames));

        for j = 1:numel(items)
            item = items{j};
            if ~isstruct(item) || ~isscalar(item)
                continue
            end
            if isfield(item, 'at_id') && ~isfield(item, 'at_type')
                iri = string(item.at_id);
                if startsWith(iri, omkg.internal.constants.KgInstanceIRIPrefix + "/")
                    linkIRIs(end+1) = iri; %#ok<AGROW>
                    if acceptsLibraryType
                        libraryLinkIRIs(end+1) = iri; %#ok<AGROW>
                    end
                end
            elseif isfield(item, 'at_type')
                [embeddedLinks, embeddedLibraryLinks] = listNodeLinks(item, libraryTypeNames);
                linkIRIs = [linkIRIs, embeddedLinks]; %#ok<AGROW>
                libraryLinkIRIs = [libraryLinkIRIs, embeddedLibraryLinks]; %#ok<AGROW>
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

function typeNames = listLibraryTypeNames()
% listLibraryTypeNames - Short names of the types the openMINDS instance library has instances of
    instanceTable = openminds.internal.listControlledInstances();
    typeNames = unique(string(instanceTable.Type));
end

function shortNames = shortTypeNames(classNames)
% shortTypeNames - "openminds.core.data.License" -> "License"
    shortNames = extractAfter(string(classNames), asManyOfPattern(wildcardPattern + "."));
end
