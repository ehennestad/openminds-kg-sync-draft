classdef KGInstanceWriter < openminds.interface.MetadataStore
% KGInstanceWriter - Write openMINDS instances to the EBRAINS Knowledge Graph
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
%   - The same holds for an object the KG embeds in a property that
%     openMINDS defines as a link (see omkg.internal.EmbeddedObjectRecord),
%     in the property it was read from. detachEmbeddedObjects replaces it by
%     a copy in every other link property, and the copy is saved and linked
%     like any new instance.
%
% LIBRARY INSTANCES:
%   - Never written. An instance is one when its identifier is an
%     openMINDS instance IRI, or when "match" finds a KG instance that
%     carries such an IRI. In the second case the instance is given that
%     IRI, and the instances that link to it link to the library instance.
%     The match is a row in Log with the action "library". The warning
%     OMKG:kgsave:LibraryMatchDropsValues names the local values that the
%     library instance does not hold, because they are not saved.
%     This match is looked for before the linked instances are saved, so
%     that none are created for an instance that is not written.
%
% NEW INSTANCES:
%   An instance without a KG identifier is created, or, with
%   NewInstanceSaveMode "match", first looked for: a KG instance of the
%   same type whose identifying properties hold the same values is
%   updated instead (see omkg.internal.kg.buildExistenceQuery). The
%   identifying properties per type are listed in
%   resources/defaults/identifying_properties.json.
%
% UPDATE:
%   With SaveMode Update, an instance whose values were read or written in
%   this MATLAB session (see omkg.internal.ReadValueRecord) is sent with
%   only the properties whose value changed since, and an instance with no
%   changed property is not sent at all (Log action "unchanged"). Without
%   a record, every property that holds a value is sent. A property
%   cleared locally is never sent, so Update does not clear it in the KG.
%
% DRY RUN:
%   With DryRun true, every step of a save runs except the writes: the
%   existence queries of "match" run, Replace is checked, and each write
%   is recorded in Log with its payload, but nothing is sent to the
%   instances endpoint and no instance is given a new identifier. An
%   instance that matches a library instance holds the openMINDS IRI while
%   the dry run runs, so that the payloads link to it as a real save does.
%   undoLocalChanges then gives it back the identifier it had, and undoes
%   the changes of detachEmbeddedObjects.
%
% REPLACE:
%   With SaveMode Replace, assertReplaceKeepsValues refuses, before
%   anything is written, to save an instance whose KG values were not all
%   kept when it was read (see omkg.internal.DroppedValueLog), and an
%   instance without a KG identifier that matches an existing KG instance:
%   replacing either would delete KG values.

    properties (SetAccess = private)
        DefaultServer (1,1) ebrains.kg.enum.KGServer
        DefaultSpace (1,1) string

        % One row per instance written, in the order written: Action
        % ("create", "update", "replace", "unchanged" for an Update that
        % had no changed property to send, or "library" for an instance
        % that matched a library instance and was not written), Type (the openMINDS type
        % name), Name (the instance's display name), Identifier (its KG
        % IRI), Space (the space it was created in; "" for an update or
        % replace), Matched (true when NewInstanceSaveMode "match"
        % found the KG instance it was written to) and Payload (the JSON-LD
        % document sent). In a dry run the rows describe the writes that
        % would be made; the Identifier of a create is the KG IRI that a
        % new instance with a blank node identifier would get.
        Log table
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

        % Existence query -> IRI of its one match (the openMINDS IRI for a
        % library instance, the KG IRI otherwise), or "" for none. Holds
        % the queries assertReplaceKeepsValues ran, so a save that follows
        % does not run them again.
        MatchedIdentifiers

        % KG IRIs of the instances this store has written, and the
        % identifiers of the objects embedded in a link property that were
        % reached through the instance that holds them. An instance
        % that several saved instances link to is reached once through
        % each of them, and is written only the first time.
        SavedIdentifiers

        % The instances that a dry run gave the openMINDS IRI of a library
        % instance, and the identifiers they had. See undoLocalChanges.
        ChangedInstances = struct('Instance', {}, 'Identifier', {})

        % The properties detachEmbeddedObjects changed in a dry run, and
        % the values they had. See undoLocalChanges.
        ChangedProperties = struct('Instance', {}, 'PropertyName', {}, 'Value', {})

        % Identifier of an embedded object -> the copy detachEmbeddedObjects
        % put in its place in another property, in this save. See
        % warnAboutUnsavedObjects.
        CopiesMade

        % Blank node identifier of an instance a dry run created -> the KG
        % IRI a real save would give it. A real save gives the instance
        % that IRI, and the existence queries of the instances that link to
        % it use it; a dry run leaves the identifier, so findLinkIdentifier
        % looks it up here.
        DryRunIdentifiers
        SpaceConfiguration omkg.internal.util.SpaceConfiguration
        Verbose (1,1) logical = true
        DryRun (1,1) logical = false
        PayloadLogFolder (1,1) string = missing % todo: Expose in constructor?
    end

    methods
        function obj = KGInstanceWriter(propValues)

            arguments
                propValues.Serializer = omkg.internal.KGSerializer()
                propValues.InstanceClient = ebrains.kg.api.InstancesClient()
                propValues.QueryClient = ebrains.kg.api.QueriesClient()
                propValues.DefaultServer (1,1) ebrains.kg.enum.KGServer
                propValues.DefaultSpace (1,1) string
                propValues.SpaceConfiguration = omkg.internal.util.SpaceConfiguration.loadDefault()
                propValues.Verbose (1,1) logical = true
                propValues.DryRun (1,1) logical = false
                propValues.SaveMode (1,1) omkg.enum.SaveMode = omkg.enum.SaveMode.Update
                propValues.NewInstanceSaveMode (1,1) string = "match"
            end
            obj.set(propValues)
            obj.IdentifyingProperties = readIdentifyingProperties();
            obj.CreatedIdentifiers = containers.Map('KeyType', 'char', 'ValueType', 'char');
            obj.CopiesMade = containers.Map('KeyType', 'char', 'ValueType', 'any');
            obj.DryRunIdentifiers = containers.Map('KeyType', 'char', 'ValueType', 'char');
            obj.MatchedIdentifiers = containers.Map('KeyType', 'char', 'ValueType', 'char');
            obj.SavedIdentifiers = containers.Map('KeyType', 'char', 'ValueType', 'logical');
            obj.Log = omkg.internal.KGInstanceWriter.emptyLog();
        end
    end

    methods (Static)
        function log = emptyLog()
        % emptyLog - A Log table with no rows
            log = table('Size', [0, 7], ...
                'VariableTypes', ["string", "string", "string", "string", "string", "logical", "string"], ...
                'VariableNames', ["Action", "Type", "Name", "Identifier", "Space", "Matched", "Payload"]);
        end
    end

    methods
        function id = save(obj, instance, options)
            arguments
                obj (1,1) omkg.internal.KGInstanceWriter
                instance (1,1) openminds.Node
                options.IsEmbedded (1,1) logical = false
            end

            % A library instance is never written: it is linked by its
            % openMINDS IRI, which the KG resolves (see below).
            % An object read embedded in a link property is part of the
            % instance that holds it, and is only written with it.
            if instance.isReference() || isLibraryInstance(instance) || ...
                    (~options.IsEmbedded && obj.wasReadEmbedded(instance)) || ...
                    (~options.IsEmbedded && isKey(obj.SavedIdentifiers, char(string(instance.id))))
                id = instance.id;
                return
            end

            if ~options.IsEmbedded && obj.matchesLibraryInstance(instance)
                % The instance is not written, so nothing it links to is
                % needed in the KG.
                linkedTypes = {};
                embeddedTypes = {};
            else
                linkedTypes = instance.getLinkedInstances();
                embeddedTypes = instance.getEmbeddedInstances();
            end

            % Recursively save linked types
            for i = 1:numel(linkedTypes)
                currentValue = linkedTypes{i};
                if isLibraryInstance(currentValue)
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
                    continue
                end
                % After detachEmbeddedObjects, an object that was read
                % embedded is only in the property it was read from.
                currentValue.save(obj, 'IsEmbedded', obj.wasReadEmbedded(currentValue));
            end

            % Recursively save embedded types
            for i = 1:numel(embeddedTypes)
                currentValue = embeddedTypes{i};
                currentValue.save(obj, 'IsEmbedded', true);
            end

            if options.IsEmbedded
                id = instance.id;
                % Embedded instances are not saved on their own.
                if obj.wasReadEmbedded(instance)
                    % Kept for warnAboutUnsavedObjects
                    obj.SavedIdentifiers(char(string(id))) = true;
                end
            else
                instanceID = string(instance.id);
                jsonDoc = instance.serialize("Serializer", obj.Serializer);

                queryJson = "";
                isMatched = false;
                if ~obj.isKgIdentifier(instanceID) && obj.NewInstanceSaveMode == "match"
                    [matchedID, queryJson] = obj.findExistingInstance(instance);
                    if matchedID ~= ""
                        instanceID = matchedID;
                        isMatched = true;
                    end
                end

                isLibraryMatch = omkg.internal.conversion.isOpenMindsInstanceIRI(instanceID);
                if isLibraryMatch
                    % A library instance is not written
                    obj.logWrite("library", instance, instanceID, "", isMatched, "")
                    obj.warnAboutDroppedValues(instance, instanceID, jsonDoc)
                    writtenID = instanceID;
                elseif obj.isKgIdentifier(instanceID)
                    obj.writeExistingInstance(instance, instanceID, jsonDoc, isMatched)
                    writtenID = instanceID;
                else
                    writtenID = obj.createInstance(instance, jsonDoc);
                    if queryJson ~= ""
                        obj.CreatedIdentifiers(char(queryJson)) = char(writtenID);
                    end
                    if obj.DryRun
                        obj.DryRunIdentifiers(char(instanceID)) = char(writtenID);
                    end
                end

                % A dry run leaves the instance's identifier as it is, so
                % that a later save does not take a KG instance that was
                % never written for an existing one. The IRI of a library
                % instance is kept until undoLocalChanges is called.
                if obj.DryRun && isLibraryMatch
                    obj.ChangedInstances(end+1) = struct( ...
                        'Instance', instance, 'Identifier', instance.id);
                    id = writtenID;
                elseif obj.DryRun
                    id = instance.id;
                else
                    id = writtenID;
                end
                obj.SavedIdentifiers(char(string(id))) = true;
            end
        end

        function detachEmbeddedObjects(obj, instances)
        % detachEmbeddedObjects - Replace embedded objects that were assigned to another link property
        %
        %   Call before the instances are checked and saved. An object that
        %   the KG embeds in a link property stays embedded only in the
        %   instance and property it was read from. Everywhere else in the
        %   graph of instances it is replaced by a copy with an identifier
        %   of its own, which is saved and linked like any new instance.
        %   The copy keeps the original as it is: saving gives an instance
        %   a KG identifier, and the original has none.
        %
        %   omkg.internal.EmbeddedObjectRecord keeps the copy for the
        %   session, so that each later save puts the same copy in, and the
        %   KG gets one instance however many saves it takes. A dry run
        %   keeps its copies to itself.
        %
        %   Instances are visited by object, not by identifier: two objects
        %   with the same KG identifier, such as one instance pulled twice,
        %   can hold different values.
            arguments
                obj (1,1) omkg.internal.KGInstanceWriter
                instances (1,:) cell
            end

            record = omkg.internal.EmbeddedObjectRecord.instance();
            % Identifier -> the objects with that identifier visited so far
            visited = containers.Map('KeyType', 'char', 'ValueType', 'any');
            pending = instances;
            while ~isempty(pending)
                instance = pending{end};
                pending(end) = [];
                if instance.isReference() || isLibraryInstance(instance)
                    continue
                end
                identifier = char(string(instance.id));
                if isKey(visited, identifier)
                    sameIdentifier = visited(identifier);
                    if any(cellfun(@(other) other == instance, sameIdentifier))
                        continue
                    end
                    visited(identifier) = [sameIdentifier, {instance}];
                else
                    visited(identifier) = {instance};
                end

                for propertyName = reshape(string(fieldnames(instance.LINKED_PROPERTIES)), 1, [])
                    children = omkg.internal.listChildren(instance, propertyName);
                    isMoved = cellfun(@(child) record.isRecorded(child) ...
                        && ~record.isEmbeddedIn(instance, propertyName, child), children);
                    if any(isMoved)
                        for i = find(isMoved)
                            children{i} = obj.copyOf(children{i});
                        end
                        if obj.DryRun
                            obj.ChangedProperties(end+1) = struct('Instance', instance, ...
                                'PropertyName', propertyName, 'Value', {{instance.(propertyName)}});
                        end
                        setChildren(instance, propertyName, children)
                    end
                    pending = [pending, children]; %#ok<AGROW>
                end
                pending = [pending, instance.getEmbeddedInstances()]; %#ok<AGROW>
            end
        end

        function copy = copyOf(obj, object)
        % copyOf - The copy of an embedded object that stands in for it in another property
        %
        %   The copy made by an earlier save of the session, if there is
        %   one, given the values that changed in object since that save,
        %   so that such an edit is sent as an update of the copy;
        %   otherwise a new copy, which a real save records in
        %   omkg.internal.EmbeddedObjectRecord.
            identifier = char(string(object.id));
            record = omkg.internal.EmbeddedObjectRecord.instance();
            if isKey(obj.CopiesMade, identifier)
                copy = obj.CopiesMade(identifier);
            elseif record.hasCopy(object)
                copy = record.getCopy(object);
                obj.carryOverValues(object, copy)
            else
                copy = copyInstance(object);
                if ~obj.DryRun
                    record.recordCopy(object, copy)
                end
            end
            obj.CopiesMade(identifier) = copy;
        end

        function carryOverValues(obj, object, copy)
        % carryOverValues - Give the copy of an embedded object what changed in the object since its last save
        %
        %   Only the properties of object that changed since the copy last
        %   took its values are set, so that an edit of the copy itself,
        %   which after the first save is what the property holds, is kept.
        %   A real save records the values carried over; a dry run records
        %   the values it replaces, for undoLocalChanges.
            record = omkg.internal.EmbeddedObjectRecord.instance();
            for propertyName = record.listChangedSinceCopy(object)
                if obj.DryRun
                    obj.ChangedProperties(end+1) = struct('Instance', copy, ...
                        'PropertyName', propertyName, 'Value', {{copy.(propertyName)}});
                end
                copy.(propertyName) = object.(propertyName);
            end
            if ~obj.DryRun
                record.recordCopiedValues(object)
            end
        end

        function undoLocalChanges(obj)
        % undoLocalChanges - Undo what a dry run changed in the local instances
        %
        %   Call at the end of a dry run, also when it failed. Does nothing
        %   after a real save. The changes are undone last first, so that a
        %   property changed twice gets back the value it had before both.
            for changed = flip(obj.ChangedInstances)
                changed.Instance.id = changed.Identifier;
            end
            obj.ChangedInstances = obj.ChangedInstances([]);
            for changed = flip(obj.ChangedProperties)
                changed.Instance.(changed.PropertyName) = changed.Value{1};
            end
            obj.ChangedProperties = obj.ChangedProperties([]);
        end

        function warnAboutUnsavedObjects(obj, instances)
        % warnAboutUnsavedObjects - Warn about embedded objects that were given without their parent
        %
        %   Call after the instances were saved. An object that the KG
        %   embeds in a link property (omkg.internal.EmbeddedObjectRecord)
        %   is only written with the instance that holds it. The warning
        %   OMKG:kgsave:EmbeddedObjectNotSaved lists each such object in
        %   instances that no saved instance holds, and whose copy in
        %   another property (see detachEmbeddedObjects) was not saved
        %   either.
            arguments
                obj (1,1) omkg.internal.KGInstanceWriter
                instances (1,:) cell
            end

            isUnsaved = cellfun(@(instance) obj.wasReadEmbedded(instance) ...
                && ~obj.isSavedHereOrAsCopy(instance), instances);
            if ~any(isUnsaved)
                return
            end

            names = cellfun(@(instance) string(sprintf('  %s "%s"', ...
                class(instance), string(instance))), instances(isUnsaved));
            warning("OMKG:kgsave:EmbeddedObjectNotSaved", ...
                ['kgsave does not save embedded objects on their own. These ', ...
                'objects were not saved:\n%s\nThey are embedded in another ', ...
                'instance in the KG. Save the instance that holds them instead.'], ...
                strjoin(names, newline))
        end

        function assertReplaceKeepsValues(obj, instances)
        % assertReplaceKeepsValues - Error if a Replace would delete KG values that were not read
        %
        %   Checks every instance a save of instances would write: the
        %   instances and the linked instances they reach, also through
        %   embedded values. Nothing is checked for SaveMode Update, which
        %   never deletes a value. With SaveMode Replace, errors with
        %
        %   - OMKG:KGMetadataStore:ReplaceOnMatchedInstance when, with
        %     NewInstanceSaveMode "match", an instance without a KG
        %     identifier matches an existing KG instance. The local
        %     instance was not read from the KG, so replacing would clear
        %     every KG value it does not hold. A match that is a library
        %     instance is not written, and neither is what only it links
        %     to, so it is no error. The existence queries run here are
        %     not run again by the save that follows.
        %   - OMKG:KGMetadataStore:ReplaceWouldDeleteValues when a KG
        %     instance was read with values left out, or holds a link
        %     where openMINDS expects an embedded value. omkg.internal.KGSerializer
        %     leaves such a property out of the payload, so a Replace
        %     would delete the KG's value of it.
        %
        %   Each error names the instances concerned.
            arguments
                obj (1,1) omkg.internal.KGInstanceWriter
                instances % openminds.Node array, or a cell array of openminds.Node
            end

            if obj.SaveMode ~= omkg.enum.SaveMode.Replace
                return
            end
            if ~iscell(instances)
                instances = num2cell(instances);
            end

            log = omkg.internal.DroppedValueLog.instance();
            problems = strings(1, 0);
            matched = strings(1, 0);
            visited = containers.Map('KeyType', 'char', 'ValueType', 'logical');
            % Each pending instance comes with whether it is embedded:
            % embedded instances are written inside their parent and are
            % never matched on their own.
            pending = reshape(instances, 1, []);
            isEmbedded = cellfun(@(instance) obj.wasReadEmbedded(instance), pending);
            while ~isempty(pending)
                instance = pending{end};
                instanceIsEmbedded = isEmbedded(end);
                pending(end) = [];
                isEmbedded(end) = [];
                identifier = char(string(instance.id));
                if instance.isReference() || isKey(visited, identifier) || isLibraryInstance(instance)
                    continue
                end
                visited(identifier) = true;

                if ~instanceIsEmbedded && ~obj.isKgIdentifier(string(identifier)) ...
                        && obj.NewInstanceSaveMode == "match"
                    matchedIRI = obj.findExistingInstance(instance);
                    if omkg.internal.conversion.isOpenMindsInstanceIRI(matchedIRI)
                        continue
                    end
                    if obj.isKgIdentifier(matchedIRI)
                        matched(end+1) = sprintf('  %s "%s": %s', class(instance), ...
                            string(instance), matchedIRI); %#ok<AGROW>
                    end
                end

                droppedPaths = [reshape(log.lookup(string(identifier)), 1, []), ...
                    embeddedLinkProperties(instance)];
                if ~isempty(droppedPaths)
                    problems(end+1) = sprintf('  %s "%s" (%s): %s', class(instance), ...
                        string(instance), identifier, strjoin(droppedPaths, ", ")); %#ok<AGROW>
                end
                linked = instance.getLinkedInstances();
                embedded = instance.getEmbeddedInstances();
                pending = [pending, linked, embedded]; %#ok<AGROW>
                isEmbedded = [isEmbedded, ...
                    cellfun(@(child) obj.wasReadEmbedded(child), linked), ...
                    true(1, numel(embedded))]; %#ok<AGROW>
            end

            if ~isempty(matched)
                error("OMKG:KGMetadataStore:ReplaceOnMatchedInstance", ...
                    ['SaveMode Replace would overwrite existing KG instances with local ', ...
                    'instances that match them by their identifying values:\n%s\n', ...
                    'Replacing would clear every KG value the local instance does not ', ...
                    'hold. Pull the KG instance and edit it, or save with SaveMode Update.'], ...
                    strjoin(matched, newline))
            end

            if ~isempty(problems)
                error("OMKG:KGMetadataStore:ReplaceWouldDeleteValues", ...
                    ['SaveMode Replace would delete KG values that were left out when ', ...
                    'these instances were read:\n%s\nSave with SaveMode Update, which ', ...
                    'keeps them, or correct them in the KG first.'], strjoin(problems, newline))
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
        %   For a match that is a library instance, returns its openMINDS
        %   IRI instead.
        %   queryJson is the query, or "". The query runs on the
        %   IN_PROGRESS stage, which holds every instance, released or not.
        %   A linked instance among the identifying values that is not
        %   saved yet is looked up the same way. If the KG does not have
        %   it, no KG instance can match and no query is run.

            kgIRI = "";
            queryJson = omkg.internal.kg.buildExistenceQuery(instance, ...
                obj.IdentifyingProperties, @(linked) obj.findLinkIdentifier(linked));
            if queryJson == ""
                return
            end
            if isKey(obj.CreatedIdentifiers, char(queryJson))
                kgIRI = string(obj.CreatedIdentifiers(char(queryJson)));
                return
            end
            if isKey(obj.MatchedIdentifiers, char(queryJson))
                kgIRI = string(obj.MatchedIdentifiers(char(queryJson)));
                return
            end

            % Two results are enough to tell one match from several.
            matches = obj.QueryClient.runDynamicQuery(queryJson, ...
                "stage", "IN_PROGRESS", "size", 2, "Server", obj.DefaultServer);
            matchedIRIs = matchIdentifiers(matches);
            if isscalar(matchedIRIs)
                libraryIRI = obj.findLibraryIRI(instance, matchedIRIs);
                if libraryIRI ~= ""
                    matchedIRIs = libraryIRI;
                end
            end

            if numel(matchedIRIs) <= 1
                obj.MatchedIdentifiers(char(queryJson)) = char(strjoin(matchedIRIs, ""));
            end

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

        function identifier = findLinkIdentifier(obj, linkedInstance)
        % findLinkIdentifier - Identifier a linked instance has, or would get from a match
            identifier = string(linkedInstance.id);
            if linkedInstance.isReference() || ~obj.isBlankNodeIdentifier(identifier) ...
                    || obj.wasReadEmbedded(linkedInstance)
                return
            end
            if isKey(obj.DryRunIdentifiers, char(identifier))
                identifier = string(obj.DryRunIdentifiers(char(identifier)));
                return
            end
            matchedIRI = obj.findExistingInstance(linkedInstance);
            if matchedIRI ~= ""
                identifier = matchedIRI;
            end
        end

        function tf = matchesLibraryInstance(obj, instance)
        % matchesLibraryInstance - Whether "match" finds a library instance for instance
        %
        %   Only looks for types that have library instances. The query is
        %   not run again when the instance is saved.
            tf = false;
            if obj.NewInstanceSaveMode ~= "match" || obj.isKgIdentifier(string(instance.id))
                return
            end
            type = openminds.enum.Types.fromClassName(class(instance));
            if isempty(openminds.internal.listControlledInstances(type))
                return
            end
            tf = omkg.internal.conversion.isOpenMindsInstanceIRI(obj.findExistingInstance(instance));
        end

        function openMindsIRI = findLibraryIRI(obj, instance, kgIRI)
        % findLibraryIRI - The openMINDS IRI of a KG instance, or "" if it is not a library instance
        %
        %   instance is the local instance that matched kgIRI. Only types
        %   with library instances are looked up. The KG node is read when
        %   its IRI is not in omkg.internal.ControlledInstanceCache yet.
        %
        %   Errors, so that no library instance is written:
        %   OMKG:kgsave:LibraryCheckFailed - the KG node cannot be read
        %   OMKG:kgsave:UnsupportedLibraryInstance - the node carries an
        %       openMINDS instance IRI that cannot be linked, such as one
        %       with a slash in the instance name
            openMindsIRI = "";
            type = openminds.enum.Types.fromClassName(class(instance));
            if isempty(openminds.internal.listControlledInstances(type))
                return
            end

            cache = omkg.internal.ControlledInstanceCache.instance();
            if cache.isKnown(kgIRI)
                openMindsIRI = cache.lookup(kgIRI);
                return
            end

            kgNode = omkg.internal.kg.fetchNode(obj.InstanceClient, ...
                omkg.internal.util.getIdentifierUUID(kgIRI), ["RELEASED", "IN_PROGRESS"], ...
                {}, obj.DefaultServer);
            if isempty(kgNode)
                error("OMKG:kgsave:LibraryCheckFailed", ...
                    ['%s "%s" matches the KG instance %s, which could not be read to ', ...
                    'check whether it is an openMINDS library instance. kgsave does ', ...
                    'not write library instances, so it does not write this one.'], ...
                    class(instance), string(instance), kgIRI)
            end
            kgNode = omkg.internal.conversion.normalizeJsonLdKeywords(kgNode);
            openMindsIRI = omkg.internal.conversion.getControlledInstanceIRI(kgNode);
            if openMindsIRI ~= ""
                cache.record(kgIRI, openMindsIRI)
                return
            end

            libraryIRIs = strings(1, 0);
            if isfield(kgNode, 'http___schema_org_identifier')
                aliases = string(kgNode.http___schema_org_identifier);
                libraryIRIs = aliases(startsWith(aliases, ...
                    omkg.internal.constants.OpenMINDSInstanceIRIPrefix));
            end
            if ~isempty(libraryIRIs)
                error("OMKG:kgsave:UnsupportedLibraryInstance", ...
                    ['%s "%s" matches the KG instance %s, which is the openMINDS ', ...
                    'library instance %s. kgsave does not write library instances, ', ...
                    'and cannot link to this one by its openMINDS IRI.'], ...
                    class(instance), string(instance), kgIRI, libraryIRIs(1))
            end
        end

        function warnAboutDroppedValues(obj, instance, openMindsIRI, jsonDoc)
        % warnAboutDroppedValues - Warn about local values that a matched library instance does not hold
        %
        %   jsonDoc is the payload of instance. Its identifying properties
        %   are what matched, so they are not compared. When the local
        %   openMINDS library does not have the instance, every other
        %   property that holds a value is listed.
            values = omkg.internal.ReadValueRecord.decodePayload(jsonDoc);
            libraryValues = struct();
            if omkg.internal.conversion.isControlledInstanceName(openMindsIRI)
                libraryInstance = omkg.internal.conversion.getControlledInstance(openMindsIRI);
                libraryValues = omkg.internal.ReadValueRecord.decodePayload( ...
                    libraryInstance.serialize("Serializer", obj.Serializer));
            end

            typeName = extractAfter(string(class(instance)), asManyOfPattern(wildcardPattern + "."));
            identifyingNames = string(obj.IdentifyingProperties.(typeName));
            droppedNames = strings(1, 0);
            for fieldName = reshape(string(fieldnames(values)), 1, [])
                propertyName = propertyNamesOfFields(fieldName);
                isKept = any(identifyingNames == propertyName) ...
                    || (isfield(libraryValues, fieldName) ...
                    && all(ismember(itemTexts(values.(fieldName)), itemTexts(libraryValues.(fieldName)))));
                if ~isKept
                    droppedNames(end+1) = propertyName; %#ok<AGROW>
                end
            end
            if isempty(droppedNames)
                return
            end

            warning("OMKG:kgsave:LibraryMatchDropsValues", ...
                ['%s "%s" matches the openMINDS library instance "%s", which is ', ...
                'used instead. These local values differ from the library ', ...
                'instance and are not saved: %s.'], class(instance), string(instance), ...
                openMindsIRI, strjoin(droppedNames, ", "))
        end

        function writeExistingInstance(obj, instance, kgIRI, jsonDoc, isMatched)
        % writeExistingInstance - Update or replace a KG instance, by SaveMode
            uuid = omkg.internal.util.getIdentifierUUID(kgIRI);
            sentValues = omkg.internal.ReadValueRecord.decodePayload(jsonDoc);

            if obj.SaveMode == omkg.enum.SaveMode.Update
                [jsonDoc, isUnchanged] = obj.keepChangedProperties(instance, kgIRI, jsonDoc, sentValues);
                if isUnchanged
                    obj.logWrite("unchanged", instance, kgIRI, "", isMatched, "")
                    if obj.Verbose && ~obj.DryRun
                        fprintf('Left instance "%s" of type "%s" as it is: no property changed.\n', ...
                            string(instance), class(instance))
                    end
                    return
                end
            end

            if ~ismissing(obj.PayloadLogFolder)
                filename = "kg_payload_" + uuid + ".jsonld";
                savePath = fullfile(obj.PayloadLogFolder, filename);
                fid = fopen(savePath, "wt");
                fileCleanup = onCleanup(@() fclose(fid));
                fwrite(fid, jsonDoc)
            end

            if obj.SaveMode == omkg.enum.SaveMode.Update
                if ~obj.DryRun
                    obj.InstanceClient.updateInstance(uuid, jsonDoc, "returnPayload", false, "Server", obj.DefaultServer);
                    obj.recordWrite(kgIRI, sentValues, false)
                end
                obj.logWrite("update", instance, kgIRI, "", isMatched, jsonDoc)
                if obj.Verbose && ~obj.DryRun
                    fprintf('Updated instance "%s" of type "%s".\n', string(instance), class(instance))
                end

            elseif obj.SaveMode == omkg.enum.SaveMode.Replace
                if ~obj.DryRun
                    obj.InstanceClient.replaceInstance(uuid, jsonDoc, "returnPayload", false, "Server", obj.DefaultServer);
                    obj.recordWrite(kgIRI, sentValues, true)
                end
                obj.logWrite("replace", instance, kgIRI, "", isMatched, jsonDoc)
                if obj.Verbose && ~obj.DryRun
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

            if obj.DryRun
                id = omkg.internal.constants.KgInstanceIRIPrefix + "/" + string(uuid);
            else
                resp = obj.InstanceClient.createNewInstanceWithId(uuid, jsonDoc, ...
                    "space", space, ...
                    "returnPayload", true, ...
                    "Server", obj.DefaultServer);
                resp = omkg.internal.conversion.normalizeJsonLdKeywords(resp);
                id = string(resp.data.at_id);
                obj.recordWrite(id, omkg.internal.ReadValueRecord.decodePayload(jsonDoc), true)
            end
            obj.logWrite("create", instance, id, space, false, jsonDoc)

            if obj.Verbose && ~obj.DryRun
                fprintf('Saved instance "%s" of type "%s" to space "%s" with id "%s".\n', ...
                    string(instance), class(instance), space, id)
            end
        end

        function [jsonDoc, isUnchanged] = keepChangedProperties(obj, instance, kgIRI, jsonDoc, sentValues)
        % keepChangedProperties - Payload with only the properties changed since the last read or write
        %
        %   isUnchanged is true when no property differs from the values
        %   recorded for kgIRI. With no record, the payload is kept whole.
            isUnchanged = false;
            recordedValues = omkg.internal.ReadValueRecord.instance().lookup(kgIRI);
            if isempty(recordedValues)
                return
            end

            fieldNames = string(fieldnames(sentValues));
            isChanged = arrayfun(@(name) ~isfield(recordedValues, name) ...
                || ~isequal(sentValues.(name), recordedValues.(name)), fieldNames);
            if ~any(isChanged)
                isUnchanged = true;
                return
            end
            if all(isChanged)
                return
            end

            % The serializer filters by property name
            propertyNames = propertyNamesOfFields(fieldNames(isChanged));
            serializer = omkg.internal.KGSerializer(PropertyFilter=reshape(propertyNames, 1, []));
            jsonDoc = instance.serialize("Serializer", serializer);
        end

        function recordWrite(~, kgIRI, sentValues, isWhole)
        % recordWrite - Record what the KG holds after a write
        %
        %   A create or replace leaves exactly the values sent. An update
        %   sets the values sent and keeps the others.
            record = omkg.internal.ReadValueRecord.instance();
            values = record.lookup(kgIRI);
            if isWhole || isempty(values)
                values = sentValues;
            else
                for name = reshape(string(fieldnames(sentValues)), 1, [])
                    values.(name) = sentValues.(name);
                end
            end
            record.record(kgIRI, values)
        end

        function logWrite(obj, action, instance, kgIRI, space, isMatched, payload)
        % logWrite - Add a row for a written instance to Log
            typeName = extractAfter(string(class(instance)), asManyOfPattern(wildcardPattern + "."));
            obj.Log(end+1, :) = {action, typeName, string(instance), string(kgIRI), ...
                string(space), isMatched, string(payload)};
        end

        function tf = isSavedHereOrAsCopy(obj, instance)
        % isSavedHereOrAsCopy - Whether this save wrote instance, or the copy that stands in for it
            tf = isKey(obj.SavedIdentifiers, char(string(instance.id)));
            identifier = char(string(instance.id));
            if ~tf && isKey(obj.CopiesMade, identifier)
                copy = obj.CopiesMade(identifier);
                tf = isKey(obj.SavedIdentifiers, char(string(copy.id)));
            end
        end

        function tf = wasReadEmbedded(~, instance)
        % wasReadEmbedded - Whether the KG embeds this instance in a link property
            tf = omkg.internal.EmbeddedObjectRecord.instance().isRecorded(instance);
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
                uuid = extractAfter(string(instance.id), "_:");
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

function propertyNames = propertyNamesOfFields(fieldNames)
% propertyNamesOfFields - Property names from the fields of a decoded payload
%
%   The field names are the property IRIs as jsondecode writes them.
    propertyNames = erase(fieldNames, [ ...
        "https___openminds_om_i_org_props_", ...  % openMINDS v4 and above
        "https___openminds_ebrains_eu_vocab_"]);  % openMINDS v3 and below
end

function texts = itemTexts(value)
% itemTexts - Each item of a decoded property value as JSON text, to compare lists
    if ischar(value)
        value = {value};
    elseif ~iscell(value)
        value = num2cell(value);
    end
    texts = strings(1, numel(value));
    for i = 1:numel(value)
        texts(i) = string(jsonencode(value{i}));
    end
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

function tf = isLibraryInstance(instance)
% isLibraryInstance - True for an instance from the openMINDS library
%
%   A library instance is identified by its openMINDS IRI and is never
%   written to the KG. Its class does not tell: the library also holds
%   instances of types that are not controlled terms, such as licenses and
%   content types, and TermSuggestion is a controlled-term type without
%   library instances.
    tf = omkg.internal.conversion.isOpenMindsInstanceIRI(string(instance.id));
end

function copy = copyInstance(instance)
% copyInstance - A new instance with the same property values and its own identifier
    copy = feval(class(instance));
    for propertyName = setdiff(reshape(string(instance.PropertyNames), 1, []), "id")
        if ~isempty(instance.(propertyName))
            copy.(propertyName) = instance.(propertyName);
        end
    end
end

function setChildren(instance, propertyName, children)
% setChildren - Set a linked property from a cell array of instances
    if isscalar(unique(cellfun(@class, children, 'UniformOutput', false)))
        instance.(propertyName) = [children{:}];
    else
        instance.(propertyName) = children;
    end
end

function propertyNames = embeddedLinkProperties(instance)
% embeddedLinkProperties - Embedded properties of an instance that hold a reference
%
%   A link written in the KG where openMINDS expects an embedded value is
%   read as a reference of the embedded type. omkg.internal.KGSerializer
%   leaves such a property out of the payload.
    propertyNames = strings(1, 0);
    for propertyName = reshape(string(fieldnames(instance.EMBEDDED_PROPERTIES)), 1, [])
        value = instance.(propertyName);
        if isempty(value)
            continue
        end
        if openminds.utility.isMixedInstance(value)
            children = value.Instances;
        else
            children = num2cell(value);
        end
        if any(cellfun(@(child) child.isReference(), children))
            propertyNames(end+1) = propertyName; %#ok<AGROW>
        end
    end
end
