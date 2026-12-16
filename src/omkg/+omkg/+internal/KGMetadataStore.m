classdef KGMetadataStore < openminds.interface.MetadataStore
% KGMetadataStore - Metadata store implementation for EBRAINS Knowledge Graph
%
% This class handles saving openMINDS instances to the EBRAINS KG with
% intelligent handling of linked vs embedded properties:
%
% LINKED PROPERTIES:
%   - Saved as separate instances in KG
%   - Referenced by ID only in parent instance
%
% EMBEDDED PROPERTIES:
%   - Serialized inline within parent instance
%   - Not saved as separate KG instances
%
% NEW INSTANCES:
%   An instance without a KG identifier is created, or, with
%   NewInstanceSaveMode "match", first looked for: a KG instance of the
%   same type whose identifying properties hold the same values is
%   updated instead (see omkg.internal.kg.buildExistenceQuery). The
%   identifying properties per type are listed in
%   resources/defaults/identifying_properties.json.

    properties (SetAccess = private)
        DefaultServer (1,1) ebrains.kg.enum.KGServer
        DefaultSpace (1,1) string
    end

    properties
        % How an instance that already has a KG identifier is written. The
        % mode lives on the store rather than on save() because
        % openminds.Node.save forwards nothing but IsEmbedded, and linked
        % instances are reached through that method. A store-level mode
        % therefore applies to every instance a single save reaches.
        SaveMode (1,1) omkg.enum.SaveMode = omkg.enum.SaveMode.Update

        % What is done with an instance that has no KG identifier: "match"
        % updates a KG instance with the same identifying values when
        % there is one, "create" always creates a new instance. See the
        % NewInstanceSaveMode preference.
        NewInstanceSaveMode (1,1) string ...
            {mustBeMember(NewInstanceSaveMode, ["match", "create"])} = "match"
    end

    properties (Access = private)
        InstanceClient = ebrains.kg.api.InstancesClient()
        QueryClient = ebrains.kg.api.QueriesClient()

        % Type short name -> names of its identifying properties
        IdentifyingProperties (1,1) struct

        % Existence query -> KG IRI of the instance this store created for
        % it. The KG's query endpoint does not list an instance right after
        % it is created, so a second instance with the same identifying
        % values in one save is matched here instead.
        CreatedIdentifiers
        SpaceConfiguration omkg.internal.util.SpaceConfiguration
        Verbose (1,1) logical = true
        PayloadLogFolder (1,1) string = missing % todo: Expose in constructor?
    end

    methods
        function obj = KGMetadataStore(propValues)

            arguments
                propValues.Serializer = omkg.internal.KGSerializer()
                propValues.InstanceClient = ebrains.kg.api.InstancesClient()
                propValues.QueryClient = ebrains.kg.api.QueriesClient()
                propValues.DefaultServer (1,1) ebrains.kg.enum.KGServer
                propValues.DefaultSpace (1,1) string
                propValues.SpaceConfiguration = omkg.internal.util.SpaceConfiguration.loadDefault()
                propValues.Verbose (1,1) logical = true
                propValues.SaveMode (1,1) omkg.enum.SaveMode = omkg.enum.SaveMode.Update
                propValues.NewInstanceSaveMode (1,1) string = "match"
            end
            obj.set(propValues)
            obj.IdentifyingProperties = readIdentifyingProperties();
            obj.CreatedIdentifiers = containers.Map('KeyType', 'char', 'ValueType', 'char');
        end
    end

    methods
        function id = save(obj, instance, options)
            arguments
                obj (1,1) omkg.internal.KGMetadataStore
                instance (1,1) openminds.Node
                options.IsEmbedded (1,1) logical = false
            end

            if instance.isReference()
                id = instance.id;
                return
            end

            linkedTypes = instance.getLinkedInstances();
            embeddedTypes = instance.getEmbeddedInstances();

            % Recursively save linked types
            for i = 1:numel(linkedTypes)
                currentValue = linkedTypes{i};
                if openminds.utility.isControlledInstance(currentValue) ...
                        && omkg.internal.conversion.isOpenMindsInstanceIRI(string(currentValue.id))
                    % A library term already exists in the KG's
                    % "controlled" space and is not saved again. The link
                    % to it goes out with the term's openMINDS IRI as @id,
                    % and that is enough: the KG resolves a link's @id
                    % against every schema:identifier alias of its
                    % instances, and each controlled instance lists its
                    % openMINDS IRI there. Verified on preprod, 2026-09-12:
                    % a Subject created with species @id
                    % .../instances/species/musMusculus was stored linking
                    % to the KG UUID of that instance.
                    %
                    % The class check alone is not enough: TermSuggestion
                    % is a controlled-term type but has no library
                    % instance, so one carrying a blank-node id must be
                    % saved like any other linked node, or the parent's
                    % payload goes out with an @id the KG rejects.
                    continue
                end
                currentValue.save(obj);
            end

            % Recursively save embedded types
            for i = 1:numel(embeddedTypes)
                currentValue = embeddedTypes{i};
                currentValue.save(obj, 'IsEmbedded', true);
            end

            if options.IsEmbedded
                id = instance.id;
                % Embedded instances are not saved on their own.
            else
                instanceID = string(instance.id);
                jsonDoc = instance.serialize("Serializer", obj.Serializer);

                queryJson = "";
                if ~obj.isKgIdentifier(instanceID) && obj.NewInstanceSaveMode == "match"
                    [matchedID, queryJson] = obj.findExistingInstance(instance);
                    if matchedID ~= ""
                        instanceID = matchedID;
                    end
                end

                if obj.isKgIdentifier(instanceID)
                    obj.writeExistingInstance(instance, instanceID, jsonDoc)
                    id = instanceID;
                else
                    id = obj.createInstance(instance, jsonDoc);
                    if queryJson ~= ""
                        obj.CreatedIdentifiers(char(queryJson)) = char(id);
                    end
                end
            end
        end

        function instances = load(~, ~) %#ok<STOUT>
            error('load is not implemented for KG Metadata Stores.')
            % Todo: load space?
        end
    end

    methods (Access = private)
        function [kgIRI, queryJson] = findExistingInstance(obj, instance)
        % findExistingInstance - The KG instance with the identifying values of instance
        %
        %   Returns the KG IRI of the one matching instance, or "" when
        %   there is none or no existence query can be built for instance.
        %   queryJson is the query, or "". The query runs on the
        %   IN_PROGRESS stage, which holds every instance, released or not.

            kgIRI = "";
            queryJson = omkg.internal.kg.buildExistenceQuery(instance, obj.IdentifyingProperties);
            if queryJson == ""
                return
            end
            if isKey(obj.CreatedIdentifiers, char(queryJson))
                kgIRI = string(obj.CreatedIdentifiers(char(queryJson)));
                return
            end

            % Two results are enough to tell one match from several.
            matches = obj.QueryClient.runDynamicQuery(queryJson, ...
                "stage", "IN_PROGRESS", "size", 2, "Server", obj.DefaultServer);
            matchedIRIs = matchIdentifiers(matches);

            if isscalar(matchedIRIs)
                kgIRI = matchedIRIs;
                if obj.Verbose
                    fprintf('Matched instance "%s" of type "%s" to the existing KG instance "%s".\n', ...
                        string(instance), class(instance), kgIRI)
                end
            elseif numel(matchedIRIs) > 1
                error('OMKG:KGMetadataStore:AmbiguousMatch', ...
                    ['Several KG instances of type "%s" hold the identifying values of ', ...
                    'instance "%s" (%s, ...). Give the instance the KG identifier of the ', ...
                    'one to update, or save with NewInstanceSaveMode="create".'], ...
                    class(instance), string(instance), strjoin(matchedIRIs, ", "))
            end
        end

        function writeExistingInstance(obj, instance, kgIRI, jsonDoc)
        % writeExistingInstance - Update or replace a KG instance, by SaveMode
            uuid = omkg.internal.util.getIdentifierUUID(kgIRI);

            if ~ismissing(obj.PayloadLogFolder)
                filename = "kg_payload_" + uuid + ".jsonld";
                savePath = fullfile(obj.PayloadLogFolder, filename);
                fid = fopen(savePath, "wt");
                fileCleanup = onCleanup(@() fclose(fid));
                fwrite(fid, jsonDoc)
            end

            if obj.SaveMode == omkg.enum.SaveMode.Update
                obj.InstanceClient.updateInstance(uuid, jsonDoc, "returnPayload", false, "Server", obj.DefaultServer);
                if obj.Verbose
                    fprintf('Updated instance "%s" of type "%s".\n', string(instance), class(instance))
                end

            elseif obj.SaveMode == omkg.enum.SaveMode.Replace
                obj.InstanceClient.replaceInstance(uuid, jsonDoc, "returnPayload", false, "Server", obj.DefaultServer);
                if obj.Verbose
                    fprintf('Replaced instance "%s" of type "%s".\n', string(instance), class(instance))
                end
            else
                error("OMKG:KGMetadataStore:UnsupportedSaveMode", ...
                    "Unsupported save mode: %s", obj.SaveMode.Name)
            end
        end

        function id = createInstance(obj, instance, jsonDoc)
        % createInstance - Create a new KG instance and return its KG IRI
        %
        %   The UUID of a blank node identifier ("_:<uuid>") becomes the KG
        %   UUID, so saving the same instance again does not create a
        %   second copy. Other instances get a new UUID.

            try
                uuid = obj.getUuidFromInstance(instance);
            catch
                uuid = matlab.lang.internal.uuid();
            end

            if obj.DefaultSpace == "auto"
                space = obj.resolveSpace(instance);
            else
                space = obj.DefaultSpace;
            end

            resp = obj.InstanceClient.createNewInstanceWithId(uuid, jsonDoc, ...
                "space", space, ...
                "returnPayload", true, ...
                "Server", obj.DefaultServer);
            resp = omkg.internal.conversion.normalizeJsonLdKeywords(resp);
            id = string(resp.data.at_id);

            if obj.Verbose
                fprintf('Saved instance "%s" of type "%s" to space "%s" with id "%s".\n', ...
                    string(instance), class(instance), space, id)
            end
        end

        function isKg = isKgIdentifier(~, identifier)
            % Check if identifier is a KG identifier (contains KG URL pattern)
            if isempty(identifier) || ~ischar(identifier) && ~isstring(identifier)
                isKg = false;
            else
                kgPrefix = omkg.internal.constants.KgInstanceIRIPrefix;
                isKg = startsWith(string(identifier), kgPrefix);
            end
        end

        function tf = isBlankNodeIdentifier(~, identifier)
            tf = startsWith(identifier, '_:');
        end

        function uuid = getUuidFromInstance(obj, instance)
            if obj.isBlankNodeIdentifier(instance.id)
                uuid = extractAfter('_:', instance.id);
            else
                error('Unsupported instance identifier.')
            end
            omkg.internal.validator.mustBeValidUUID(uuid)
        end

        function space = resolveSpace(obj, instance)
            type = openminds.enum.Types.fromClassName(class(instance));
            space = obj.SpaceConfiguration.getSpace(type);
        end
    end
end

function identifyingProperties = readIdentifyingProperties()
% readIdentifyingProperties - Type short name -> identifying property names
    filePath = fullfile(omkg.toolboxdir(), 'omkg', 'resources', 'defaults', ...
        'identifying_properties.json');
    identifyingProperties = jsondecode(fileread(filePath));
    % jsondecode renames the leading-underscore comment key to x_comment
    identifyingProperties = rmfield(identifyingProperties, 'x_comment');
end

function kgIRIs = matchIdentifiers(matches)
% matchIdentifiers - The @id of each result of a query, as a string row
    if isempty(matches)
        kgIRIs = string.empty(1, 0);
        return
    end
    if ~iscell(matches)
        matches = num2cell(matches);
    end
    kgIRIs = string(cellfun(@(match) char(match.x_id), matches, 'UniformOutput', false));
    kgIRIs = reshape(kgIRIs, 1, []);
end
