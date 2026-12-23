classdef KGDeserializer < openminds.base.Deserializer
% KGDeserializer - Build openMINDS instances from Knowledge Graph nodes
%
%   Reads the nodes the KG API returns and builds linked openMINDS
%   instances from them. openMINDS_MATLAB's Deserializer does the generic
%   work: it builds one instance per node, wires the links between the
%   nodes, resolves links to controlled terms from the instance library,
%   and reports, once per read, the nodes it could not build and the
%   properties it had to drop. This class adds only what is specific to
%   the KG, in parseToStructs:
%
%   - The KG field names are turned into openMINDS property names, and the
%     KG's bookkeeping fields are removed (omkg.internal.kg.simplifyNode).
%   - A property the KG stores under its name from before openMINDS v4 is
%     moved to its current name (src/omkg/resources/defaults/legacy_property_names.json).
%   - A link to a controlled instance is given the instance's openMINDS IRI,
%     so that it is resolved from the local instance library. The KG IRI
%     to openMINDS IRI lookup comes from omkg.internal.ControlledInstanceCache.
%   - A value written in a form openMINDS does not accept is changed to
%     the form it accepts when the meaning is clear, and dropped when it is
%     not. The changes are:
%       * text holding a KG UUID or KG IRI on a linked property becomes a
%         link to that KG instance; other text on a linked property is
%         dropped;
%       * a number written as text becomes a number; text that is not a
%         number is dropped;
%       * a timestamp on a date-only property becomes its date; other
%         text that is not a date (such as a year alone) is dropped;
%       * an empty value (null, "", []) is dropped.
%   - An object embedded in a property that openMINDS defines as a link is
%     given a blank node identifier. openMINDS cannot build a controlled
%     term without one.
%   - A node whose type the active openMINDS version does not have is
%     skipped.
%
%   Every change and skip is collected and reported once, at the end of
%   the read, in the warning OMKG:KGDeserializer:ChangedValues. The
%   changes are also kept in the Changes property.
%
%   For each KG node read, the paths of the properties whose values the
%   instance will not hold are written to omkg.internal.DroppedValueLog:
%   the values dropped above, empty text, and properties the type does
%   not have. kgsave reads the log to refuse a SaveMode Replace that
%   would delete them from the KG.
%
%   The deserializer reads with UnreadableNodePolicy "warning". Under
%   that policy, openminds.base.Deserializer keeps a list that breaks a
%   rule of the schema (too few items, duplicates) as it is and records it
%   in the node's SchemaViolations property, and leaves out, with a
%   warning, a node whose links cannot be wired, so the other nodes are
%   still read.
%
%   Example:
%       kgNodes = client.getInstancesBulk(identifiers);
%       instances = omkg.internal.KGDeserializer().deserialize(kgNodes);
%
%   See also openminds.base.Deserializer, omkg.internal.kg.downloadGraph

    properties (SetAccess = private)
        % Changes - What was changed to read the last batch of nodes
        %   A struct array with one element per change and the fields:
        %     Identifier - @id of the KG node the change was made in
        %     Property   - Path of the property in that node, such as
        %                  "studiedState(2).age.value"; "" for a skipped node
        %     Change     - What was done, in words
        Changes = struct('Identifier', {}, 'Property', {}, 'Change', {})
    end

    properties (Access = private)
        % Per openMINDS type name, a struct mapping legacy property names
        % to current names. Read once, when the deserializer is created.
        LegacyPropertyNames struct

        ControlledInstanceCache omkg.internal.ControlledInstanceCache

        % Paths of the values left out in the last read, as a struct
        % array with the fields Identifier (@id of the KG node) and
        % Property (path of the property in that node)
        DroppedValues = struct('Identifier', {}, 'Property', {})
    end

    properties (Constant, Access = private)
        UUIDPattern = "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
        DatePattern = "^\d{4}-\d{2}-\d{2}"
    end

    methods
        function obj = KGDeserializer()
            obj.UnreadableNodePolicy = "warning";
            obj.LegacyPropertyNames = readLegacyPropertyNames();
            obj.ControlledInstanceCache = omkg.internal.ControlledInstanceCache.instance();
        end

        function instances = deserialize(obj, data)
        % deserialize - Build instances from KG nodes and record the values read
        %
        %   The values of each instance read are kept in
        %   omkg.internal.ReadValueRecord, so that kgsave with SaveMode
        %   Update can send only the properties changed since. Where the
        %   KG embeds an object in a link property is kept in
        %   omkg.internal.EmbeddedObjectRecord, so that kgsave writes it
        %   back embedded.
            instances = deserialize@openminds.base.Deserializer(obj, data);
            % The values are recorded as kgsave would send them, which
            % depends on the embedded objects, so those come first.
            omkg.internal.EmbeddedObjectRecord.instance().recordInstances(instances);
            omkg.internal.ReadValueRecord.instance().recordInstances(instances);
        end
    end

    methods (Access = protected)
        function rawStructs = parseToStructs(obj, kgNodes)
            obj.Changes = obj.Changes([]);
            obj.DroppedValues = obj.DroppedValues([]);

            kgNodes = omkg.internal.kg.simplifyNode(kgNodes);
            if ~iscell(kgNodes)
                kgNodes = num2cell(kgNodes);
            end

            rawStructs = cell(1, numel(kgNodes));
            for i = 1:numel(kgNodes)
                rawStructs{i} = obj.prepareNode(kgNodes{i}, nodeIdentifier(kgNodes{i}), "");
            end
            rawStructs = rawStructs(~cellfun(@isempty, rawStructs));

            obj.reportChanges()
            obj.logDroppedValues(kgNodes)
        end
    end

    methods (Access = private)
        function node = prepareNode(obj, node, documentId, pathPrefix)
        % prepareNode - Make one node, or one embedded node, readable by openMINDS
        %
        %   documentId is the @id of the KG node that holds this node, used
        %   to report changes. pathPrefix is the property path from that KG
        %   node to this one, "" for the KG node itself. Returns [] for a
        %   node that cannot be read at all.

            if ~isfield(node, 'at_type')
                return % openMINDS reports a node without a type
            end

            typeIRI = string(node.at_type);
            if ~isscalar(typeIRI)
                return % openMINDS reports a node with more than one type
            end
            node.at_type = char(typeIRI);

            try
                type = openminds.enum.Types.fromAtType(typeIRI);
            catch
                obj.addChange(documentId, pathPrefix, sprintf( ...
                    'skipped: the type "%s" is not in openMINDS %s', ...
                    typeIRI, openminds.getModelVersion()))
                node = [];
                return
            end

            node = obj.renameLegacyProperties(node, string(type));
            metaType = openminds.introspection.fromClassName(type.ClassName);

            fieldNames = reshape(string(fieldnames(node)), 1, []);
            propertyNames = metaType.getPropertyNamesFromFieldNames(fieldNames);

            for i = 1:numel(fieldNames)
                fieldName = fieldNames(i);
                propertyName = propertyNames(i);
                if startsWith(fieldName, "at_")
                    continue
                end

                value = node.(fieldName);
                path = pathPrefix + fieldName;

                if omkg.internal.isEmptyValue(value)
                    % Empty text is a value in the KG; null is not
                    if ischar(value)
                        obj.addDroppedValue(documentId, path)
                    end
                    node = rmfield(node, fieldName);
                    continue
                end

                if ~ismember(propertyName, metaType.PropertyNames)
                    obj.addDroppedValue(documentId, path)
                    continue % openMINDS drops and reports it
                end

                if metaType.isPropertyWithLinkedType(propertyName) ...
                        || metaType.isPropertyWithEmbeddedType(propertyName)
                    value = obj.prepareNodeValues(value, metaType, propertyName, documentId, path);
                else
                    value = obj.prepareLiteral(value, metaType, propertyName, documentId, path);
                end

                if isempty(value)
                    node = rmfield(node, fieldName);
                else
                    node.(fieldName) = value;
                end
            end
        end

        function value = prepareNodeValues(obj, value, metaType, propertyName, documentId, path)
        % prepareNodeValues - Prepare the links and embedded nodes of one property
        %
        %   Returns a struct for one item, a cell array of structs for
        %   several, or [] when no item is left.

            items = listItems(value);
            isList = numel(items) > 1;
            keep = true(1, numel(items));

            for j = 1:numel(items)
                item = items{j};
                itemPath = path;
                if isList
                    itemPath = sprintf("%s(%d)", path, j);
                end

                if isstruct(item) && isfield(item, 'at_id') && ~isfield(item, 'at_type')
                    items{j} = obj.prepareLink(item);
                elseif isstruct(item) && isfield(item, 'at_type')
                    items{j} = obj.prepareNode(item, documentId, itemPath + ".");
                    keep(j) = ~isempty(items{j});
                    if keep(j) && ~isfield(item, 'at_id') ...
                            && metaType.isPropertyWithLinkedType(propertyName)
                        items{j}.at_id = char("_:" + matlab.lang.internal.uuid());
                    end
                elseif isTextScalar(item) && metaType.isPropertyWithLinkedType(propertyName)
                    [items{j}, keep(j)] = obj.textToLink(item, documentId, itemPath);
                else
                    obj.addChange(documentId, itemPath, ...
                        "dropped: a value that is neither a link nor an embedded node")
                    keep(j) = false;
                end
            end

            items = items(keep);
            if isempty(items)
                value = [];
            elseif isscalar(items)
                value = items{1};
            else
                value = items;
            end
        end

        function link = prepareLink(obj, link)
        % prepareLink - Give a link to a library controlled instance its openMINDS IRI
        %
        %   Other links keep their KG IRI. openMINDS wires them to a node
        %   of the same read when there is one, and keeps them as
        %   references otherwise.

            kgIRI = string(link.at_id);
            cache = obj.ControlledInstanceCache;
            if cache.isKnown(kgIRI)
                openMindsIRI = cache.lookup(kgIRI);
                if omkg.internal.conversion.isControlledInstanceName(openMindsIRI)
                    link.at_id = char(openMindsIRI);
                end
            end
        end

        function [link, isKept] = textToLink(obj, text, documentId, path)
        % textToLink - Read text on a linked property as a link to a KG instance
            text = strtrim(string(text));
            uuid = omkg.internal.util.getIdentifierUUID(text);
            isKept = ~isempty(regexp(uuid, obj.UUIDPattern, 'once'));
            if isKept
                link = struct('at_id', char(omkg.internal.constants.KgInstanceIRIPrefix + "/" + uuid));
                obj.addChange(documentId, path, "read text holding a KG UUID as a link")
            else
                link = [];
                obj.addChange(documentId, path, sprintf( ...
                    'dropped: text where a link is expected ("%s")', shorten(text)))
            end
        end

        function value = prepareLiteral(obj, value, metaType, propertyName, documentId, path)
        % prepareLiteral - Change text to the number or date its property expects

            if ~isTextValue(value)
                return
            end

            declaredClass = declaredClassName(metaType, propertyName);

            if ismember(declaredClass, ["double", "int64"])
                text = string(value);
                numbers = str2double(text);
                if any(isnan(numbers))
                    obj.addChange(documentId, path, sprintf( ...
                        'dropped: text where a number is expected ("%s")', shorten(strjoin(text, ", "))))
                    value = [];
                else
                    obj.addChange(documentId, path, "read text as a number")
                    value = numbers;
                end

            elseif metaType.isPropertyDateOnly(propertyName)
                text = string(value);
                datePart = regexp(text, obj.DatePattern, 'match', 'once');
                if isscalar(text) && ~isempty(datePart) && strlength(datePart) > 0
                    if datePart ~= text
                        obj.addChange(documentId, path, sprintf( ...
                            'read the timestamp "%s" as its date', text))
                    end
                    value = char(datePart);
                else
                    obj.addChange(documentId, path, sprintf( ...
                        'dropped: text that is not a date ("%s")', shorten(strjoin(text, ", "))))
                    value = [];
                end
            end
        end

        function node = renameLegacyProperties(obj, node, typeName)
        % renameLegacyProperties - Move values stored under pre-v4 names to their current names
        %
        %   The value is moved when the current name holds no value. When it
        %   does, that value is kept and the legacy copy is dropped: some KG
        %   nodes hold the same value under both names.

            if ~isfield(obj.LegacyPropertyNames, typeName)
                return
            end

            aliases = obj.LegacyPropertyNames.(typeName);
            for legacyName = reshape(string(fieldnames(aliases)), 1, [])
                if ~isfield(node, legacyName)
                    continue
                end
                currentName = string(aliases.(legacyName));
                currentHoldsValue = isfield(node, currentName) ...
                    && ~omkg.internal.isEmptyValue(node.(currentName));
                if ~currentHoldsValue
                    node.(currentName) = node.(legacyName);
                end
                node = rmfield(node, legacyName);
            end
        end

        function addChange(obj, documentId, path, change)
            obj.Changes(end+1) = struct( ...
                'Identifier', string(documentId), ...
                'Property', string(path), ...
                'Change', string(change));

            % A skipped KG node is not read at all. A skipped embedded
            % node, or a dropped value, is missing from the node read.
            if startsWith(change, ["dropped", "skipped"]) && path ~= ""
                obj.addDroppedValue(documentId, path)
            end
        end

        function addDroppedValue(obj, documentId, path)
            obj.DroppedValues(end+1) = struct( ...
                'Identifier', string(documentId), ...
                'Property', strip(string(path), 'right', '.'));
        end

        function logDroppedValues(obj, kgNodes)
        % logDroppedValues - Write the paths left out of each KG node to the log
        %
        %   Every node of the read gets an entry, empty when nothing was
        %   left out, so a later read replaces what an earlier one logged.
            log = omkg.internal.DroppedValueLog.instance();
            % string() keeps the comparison defined when nothing was dropped
            droppedIdentifiers = string([obj.DroppedValues.Identifier]);
            droppedPaths = string([obj.DroppedValues.Property]);
            for i = 1:numel(kgNodes)
                identifier = nodeIdentifier(kgNodes{i});
                if identifier == ""
                    continue
                end
                log.record(identifier, reshape(droppedPaths(droppedIdentifiers == identifier), 1, []))
            end
        end

        function reportChanges(obj)
        % reportChanges - One warning that lists every change of this read
            if isempty(obj.Changes)
                return
            end

            lines = strings(1, numel(obj.Changes));
            for i = 1:numel(obj.Changes)
                change = obj.Changes(i);
                if change.Property == ""
                    lines(i) = sprintf("  %s: %s", change.Identifier, change.Change);
                else
                    lines(i) = sprintf("  %s, %s: %s", change.Identifier, change.Property, change.Change);
                end
            end

            numNodes = numel(unique([obj.Changes.Identifier]));
            warning('OMKG:KGDeserializer:ChangedValues', ...
                ['%d values in %d of the KG nodes were changed or dropped to ', ...
                'fit openMINDS %s:\n%s'], numel(obj.Changes), numNodes, ...
                openminds.getModelVersion(), strjoin(lines, newline))
        end
    end
end

function nameTable = readLegacyPropertyNames()
    filePath = fullfile(omkg.toolboxdir(), 'omkg', 'resources', 'defaults', ...
        'legacy_property_names.json');
    nameTable = jsondecode(fileread(filePath));
    % jsondecode renames the leading-underscore comment key to x_comment
    if isfield(nameTable, 'x_comment')
        nameTable = rmfield(nameTable, 'x_comment');
    end
end

function identifier = nodeIdentifier(node)
    identifier = "";
    if isstruct(node) && isfield(node, 'at_id') && isTextScalar(node.at_id)
        identifier = string(node.at_id);
    end
end

function items = listItems(value)
% listItems - The items of a property value, as a row cell array
    if iscell(value)
        items = reshape(value, 1, []);
    elseif isstruct(value)
        items = reshape(num2cell(value), 1, []);
    elseif isstring(value) && ~isscalar(value)
        items = reshape(num2cell(value), 1, []);
    else
        items = {value};
    end
end

function className = declaredClassName(metaType, propertyName)
% declaredClassName - The class a property's declaration names, such as "double"
    metaProperty = findobj(metaType.MetaClassHandle.PropertyList, 'Name', propertyName);
    className = "";
    if ~isempty(metaProperty) && ~isempty(metaProperty.Validation) ...
            && ~isempty(metaProperty.Validation.Class)
        className = string(metaProperty.Validation.Class.Name);
    end
end

function tf = isTextScalar(value)
    tf = ischar(value) && (isrow(value) || isempty(value)) || isStringScalar(value);
end

function tf = isTextValue(value)
% isTextValue - Text, or a list of text (a cell of char or a string array)
    tf = ischar(value) || isstring(value) ...
        || (iscell(value) && ~isempty(value) && all(cellfun(@isTextScalar, value)));
end

function text = shorten(text)
    text = string(text);
    if strlength(text) > 60
        text = extractBefore(text, 58) + "...";
    end
end
