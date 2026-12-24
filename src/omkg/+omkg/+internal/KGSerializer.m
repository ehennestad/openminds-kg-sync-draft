classdef KGSerializer < openminds.internal.serializer.JsonLdSerializer
% KGSerializer - Serializer that creates json-ld for the Knowledge Graph
%
%   An embedded property that holds a reference is left out of the
%   payload, with the warning OMKG:kgsave:EmbeddedValueIsLink. Such a
%   value is read from a KG document that has a link where openMINDS
%   expects an embedded value: openMINDS_MATLAB reads the link as a
%   reference of the embedded type, which holds nothing to write. Left
%   out, the property keeps its KG value when an instance is updated.
%
%   The reverse, an object that was read embedded in a property openMINDS
%   defines as a link, is written embedded in the property it was read from
%   (see omkg.internal.EmbeddedObjectRecord).

% Todo:
%
% When saving,
% - recursive should be true/inf, and links should be followed to the end

    properties
        % Will only serialize properties in this list. Useful for targeted
        % patch operations.
        PropertyFilter (1,:) string = string.empty
    end

    methods
        function obj = KGSerializer(config, kgOptions)
            arguments
                config.RecursionDepth = 0
                config.IncludeIdentifier (1,1) logical = false % Should this be fixed?
                config.EnableCaching (1,1) logical = true
                config.EnableValidation (1,1) logical = true
                config.PrettyPrint (1,1) logical = true
                kgOptions.PropertyFilter (1,:) string = string.empty
            end
            config.PropertyNameSyntax = "expanded"; % compact not supported for KG
            config.IncludeEmptyProperties = false; % minimize payloads
            config.OutputMode = "multiple";

            nvPairs = namedargs2cell(config);
            obj = obj@openminds.internal.serializer.JsonLdSerializer(nvPairs{:})
            obj.PropertyFilter = kgOptions.PropertyFilter;
        end
    end

    methods (Access = protected)
        function values = doForLinkedEdge(obj, parentNode, propertyName, children)
        % doForLinkedEdge - A link per child, or the child itself if it was read embedded here
        %
        %   A child that was read embedded in another instance or property
        %   has only a blank node identifier, so a link to it would name
        %   nothing in the KG. kgsave puts a copy in its place first
        %   (omkg.internal.KGInstanceWriter/detachEmbeddedObjects); meeting
        %   one here raises OMKG:kgsave:EmbeddedObjectOutOfPlace.
            record = omkg.internal.EmbeddedObjectRecord.instance();
            values = cell(1, numel(children));
            for i = 1:numel(children)
                if record.isEmbeddedIn(parentNode, propertyName, children{i})
                    value = obj.transform(children{i});
                    if isfield(value, 'at_id')
                        value = rmfield(value, 'at_id');
                    end
                    values{i} = value;
                elseif record.isRecorded(children{i})
                    error("OMKG:kgsave:EmbeddedObjectOutOfPlace", ...
                        ['%s "%s" in the property "%s" of %s "%s" was read embedded in ', ...
                        'another instance or property. It has no KG identifier to link ', ...
                        'to, so the instance is not written.'], class(children{i}), ...
                        string(children{i}), propertyName, class(parentNode), string(parentNode))
                else
                    values(i) = doForLinkedEdge@openminds.internal.serializer.JsonLdSerializer( ...
                        obj, parentNode, propertyName, children(i));
                end
            end
        end

        function values = doForEmbeddedEdge(obj, parentNode, propertyName, children)
        % doForEmbeddedEdge - No values for an embedded property that holds a reference
        %
        %   The traversal passes only properties that hold a value, so no
        %   values tells setPropertyValue to leave the property out.
            if any(cellfun(@(child) child.isReference(), children))
                warning('OMKG:kgsave:EmbeddedValueIsLink', ...
                    ['The property "%s" of %s "%s" holds a link where openMINDS ', ...
                    'expects an embedded value, so it is not saved. A KG instance ', ...
                    'that is updated keeps its value of "%s"; a new instance is ', ...
                    'created without it.'], ...
                    propertyName, class(parentNode), string(parentNode), propertyName)
                values = {};
            else
                values = doForEmbeddedEdge@openminds.internal.serializer.JsonLdSerializer( ...
                    obj, parentNode, propertyName, children);
            end
        end

        function result = setPropertyValue(obj, result, node, propertyName, values)
        % setPropertyValue - Leave out a property that doForEmbeddedEdge gave no values
            if isempty(values)
                if isfield(result, propertyName)
                    result = rmfield(result, propertyName);
                end
            else
                result = setPropertyValue@openminds.internal.serializer.JsonLdSerializer( ...
                    obj, result, node, propertyName, values);
            end
        end

        function allStructs = postProcessDocuments(obj, allStructs)
            arguments
                obj (1,1) openminds.internal.serializer.JsonLdSerializer
                allStructs (1,:) {omkg.internal.validator.mustBeCellOfStructs}
            end

            % Apply property filter if present
            if ~isempty(obj.PropertyFilter)
                % Only keep property names in the PropertyFilter array
                WHITE_LIST = ["at_id", "at_type"]; % Need to keep these
                obj.PropertyFilter = unique([obj.PropertyFilter, WHITE_LIST]);

                for i = 1:numel(allStructs)
                    currentStruct = allStructs{i};

                    currentFields = fieldnames(currentStruct);
                    fieldsRemove = setdiff(currentFields, obj.PropertyFilter);

                    currentStruct = rmfield(currentStruct, fieldsRemove);
                    allStructs{i} = currentStruct;
                end
            end
            allStructs = postProcessDocuments@openminds.internal.serializer.JsonLdSerializer(obj, allStructs);
        end
    end
end
