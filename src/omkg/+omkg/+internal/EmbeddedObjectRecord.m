classdef (Sealed) EmbeddedObjectRecord < handle
% EmbeddedObjectRecord - Where the KG embeds an object in a property openMINDS defines as a link
%
%   Some KG documents embed an object in a property that openMINDS defines
%   as a link, for example a ContentType with only a name in the format of
%   a WebResource. This record keeps, for each such object read in this
%   MATLAB session, the instance and the property it was read from.
%   omkg.internal.KGDeserializer fills it. kgsave uses it to write the
%   object back embedded in that property. In any other property the
%   object is saved as an openMINDS link requires, as an instance of its
%   own.
%
%   The objects do not carry this information themselves: they have an
%   ordinary blank node identifier, by which the record finds them. An
%   instance loaded from a MAT file, or read in another session, is not in
%   the record, and its embedded objects are saved as links.
%
%   Reading a KG instance again adds to the record and removes nothing,
%   because instances from an earlier read can still be in use.
%
%   Usage:
%       record = omkg.internal.EmbeddedObjectRecord.instance();
%       record.recordInstances(instances)               % after a read
%       record.isEmbeddedIn(parent, "format", object)
%       omkg.internal.EmbeddedObjectRecord.instance(Reset=true)  % forget all
%
%   See also kgsave, omkg.internal.KGInstanceWriter, omkg.internal.ReadValueRecord

    properties (Access = private)
        % Identifier of an object -> the place it was read from, as
        % "<identifier of the instance that holds it> <property name>"
        PlaceByIdentifier
    end

    methods (Access = private)
        function obj = EmbeddedObjectRecord()
            obj.PlaceByIdentifier = containers.Map('KeyType', 'char', 'ValueType', 'char');
        end
    end

    methods (Static)
        function obj = instance(options)
        % instance - The record shared by all reads and saves of the session
            arguments
                options.Reset (1,1) logical = false
            end

            persistent singletonInstance

            if options.Reset || isempty(singletonInstance) || ~isvalid(singletonInstance)
                singletonInstance = omkg.internal.EmbeddedObjectRecord();
            end
            obj = singletonInstance;
        end
    end

    methods
        function recordInstances(obj, instances)
        % recordInstances - Record the embedded objects of instances just read from the KG
        %
        %   Right after a read, an instance in a linked property that has a
        %   blank node identifier was embedded there: a link has the
        %   identifier of the instance it names.
            arguments
                obj (1,1) omkg.internal.EmbeddedObjectRecord
                instances cell
            end

            pending = reshape(instances, 1, []);
            while ~isempty(pending)
                parent = pending{end};
                pending(end) = [];

                for propertyName = reshape(string(fieldnames(parent.LINKED_PROPERTIES)), 1, [])
                    children = omkg.internal.listChildren(parent, propertyName);
                    for i = 1:numel(children)
                        identifier = string(children{i}.id);
                        if children{i}.isReference() || ~startsWith(identifier, "_:")
                            continue
                        end
                        obj.PlaceByIdentifier(char(identifier)) = placeOf(parent, propertyName);
                        pending{end+1} = children{i}; %#ok<AGROW>
                    end
                end

                embedded = parent.getEmbeddedInstances();
                isReference = cellfun(@(child) child.isReference(), embedded);
                pending = [pending, embedded(~isReference)]; %#ok<AGROW>
            end
        end

        function tf = isRecorded(obj, object)
        % isRecorded - Whether an instance was read as an object embedded in a link property
            arguments
                obj (1,1) omkg.internal.EmbeddedObjectRecord
                object (1,1) openminds.Node
            end
            tf = isKey(obj.PlaceByIdentifier, char(string(object.id)));
        end

        function tf = isEmbeddedIn(obj, parent, propertyName, object)
        % isEmbeddedIn - Whether object was read embedded in this property of parent
            arguments
                obj (1,1) omkg.internal.EmbeddedObjectRecord
                parent (1,1) openminds.Node
                propertyName (1,1) string
                object (1,1) openminds.Node
            end
            tf = obj.isRecorded(object) && strcmp( ...
                obj.PlaceByIdentifier(char(string(object.id))), placeOf(parent, propertyName));
        end
    end
end

function place = placeOf(parent, propertyName)
    place = char(string(parent.id) + " " + propertyName);
end
