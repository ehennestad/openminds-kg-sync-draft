classdef (Sealed) ReadValueRecord < handle
% ReadValueRecord - The values of each KG instance as last read or written
%
%   kgsave with SaveMode Update sends only the properties whose value
%   differs from the one recorded here for the KG instance, and makes no
%   request when none differs. omkg.internal.KGDeserializer records every
%   KG instance it reads (kgpull, kglist, kgquery, omkg.KGMetadataStore),
%   and omkg.internal.KGInstanceWriter records what the KG holds after
%   each write. The record lasts for the MATLAB session; an instance
%   loaded from a MAT file, or read in another session, has none, and an
%   Update then sends every property that holds a value.
%
%   A value is recorded as omkg.internal.KGSerializer writes it, decoded
%   by jsondecode: one field per property, named as jsondecode names the
%   property IRI, so a recorded value and a value about to be sent are
%   compared in the same form.
%
%   Usage:
%       record = omkg.internal.ReadValueRecord.instance();
%       record.recordInstances(instances)      % after a read
%       values = record.lookup(kgIRI)          % struct, or [] if none
%       record.record(kgIRI, values)
%       omkg.internal.ReadValueRecord.instance(Reset=true)  % forget all
%
%   See also kgsave, omkg.internal.KGInstanceWriter

    properties (Access = private)
        ValuesByIdentifier
    end

    methods (Access = private)
        function obj = ReadValueRecord()
            obj.ValuesByIdentifier = containers.Map('KeyType', 'char', 'ValueType', 'any');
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
                singletonInstance = omkg.internal.ReadValueRecord();
            end
            obj = singletonInstance;
        end

        function values = decodePayload(jsonDoc)
        % decodePayload - The property values of a JSON-LD payload, as a struct
        %
        %   The JSON-LD keywords (@id, @type, @context) are left out.
            values = jsondecode(jsonDoc);
            keywordFields = intersect(fieldnames(values), {'x_id', 'x_type', 'x_context'});
            values = rmfield(values, keywordFields);
        end
    end

    methods
        function record(obj, identifier, values)
        % record - Set the recorded values of a KG instance
            arguments
                obj (1,1) omkg.internal.ReadValueRecord
                identifier (1,1) string
                values (1,1) struct
            end
            obj.ValuesByIdentifier(char(identifier)) = values;
        end

        function values = lookup(obj, identifier)
        % lookup - The recorded values of a KG instance, or [] when there are none
            arguments
                obj (1,1) omkg.internal.ReadValueRecord
                identifier (1,1) string
            end

            values = [];
            if isKey(obj.ValuesByIdentifier, char(identifier))
                values = obj.ValuesByIdentifier(char(identifier));
            end
        end

        function recordInstances(obj, instances)
        % recordInstances - Record the values of instances just read from the KG
        %
        %   Each instance with a KG identifier is serialized as kgsave would
        %   send it. References and library instances hold no values of
        %   their own and are skipped.
            arguments
                obj (1,1) omkg.internal.ReadValueRecord
                instances cell
            end

            serializer = omkg.internal.KGSerializer();
            % A link where an embedded value belongs is reported when the
            % instance is saved, not each time it is read.
            warningState = warning('off', 'OMKG:kgsave:EmbeddedValueIsLink');
            restoreWarning = onCleanup(@() warning(warningState));

            for i = 1:numel(instances)
                instance = instances{i};
                identifier = string(instance.id);
                if instance.isReference() || ~startsWith(identifier, omkg.internal.constants.KgInstanceIRIPrefix)
                    continue
                end
                try
                    jsonDoc = instance.serialize("Serializer", serializer);
                catch
                    % An instance the serializer refuses cannot be saved
                    % either; saving it raises the same error. Without a
                    % record, an Update would send every property.
                    continue
                end
                obj.record(identifier, obj.decodePayload(jsonDoc));
            end
        end
    end
end
