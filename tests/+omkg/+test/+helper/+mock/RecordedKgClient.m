classdef RecordedKgClient < ebrains.kg.api.InstancesClient
% RecordedKgClient - A KG API client that answers from a recording of real responses
%
%   Serves the response bodies of a KG recording instead of calling the
%   KG, so kglist and kgpull can be run on real KG data offline, in tests
%   and benchmarks. A recording is a folder with:
%
%       requests.csv   One row per recorded request, with the columns
%                      label and bodyFile (among others)
%       bodies/        One JSON file per response body
%
%   Recordings are made with scripts/kg/fetchKgDocuments.m in the
%   openminds-fixtures repository. Only list requests are used: rows whose
%   label is "instances_<TypeName>_from<offset>".
%
%   listInstances(type) returns the recorded page of that type, decoded
%   with jsondecode as the real client decodes it, whatever space, offset
%   or size is asked for. getInstance and getInstancesBulk return the
%   recorded nodes with the requested identifiers, taken from every
%   recorded page. A node the recording does not hold is missing: a single
%   request errors with the client's NotFound identifier, a bulk request
%   leaves it out. RequestedIdentifiers records the identifiers asked for.
%
%   With RefusesSingleInstanceReads true, getInstance, and getInstancesBulk
%   for one identifier without RawOutput, error with the client's Forbidden
%   identifier: the real client sends both to GET /instances/{id}, which
%   refuses a user without curator rights in the instance's space.
%
%   Example:
%       client = omkg.test.helper.mock.RecordedKgClient(recordingFolder);
%       people = kglist("Person", Client=client);

    properties (SetAccess = private)
        % Folder of the recording
        RecordingFolder (1,1) string

        % Short type names that have a recorded list page
        TypeNames (1,:) string = string.empty(1, 0)

        % Identifiers given to getInstance and getInstancesBulk, in order
        RequestedIdentifiers (1,:) string = string.empty(1, 0)
    end

    properties
        % Whether reads that go to GET /instances/{id} are refused (403)
        RefusesSingleInstanceReads (1,1) logical = false
    end

    properties (Access = private)
        % Type name -> decoded nodes of its recorded page (cell row)
        PagesByType

        % KG IRI -> decoded node
        NodesById
    end

    methods
        function obj = RecordedKgClient(recordingFolder)
            arguments
                recordingFolder (1,1) string {mustBeFolder}
            end

            obj.RecordingFolder = recordingFolder;
            obj.PagesByType = containers.Map('KeyType', 'char', 'ValueType', 'any');
            obj.NodesById = containers.Map('KeyType', 'char', 'ValueType', 'any');
            obj.loadRecording()
        end

        function result = listInstances(obj, type, varargin)
            typeName = string(type);
            if contains(typeName, "/")
                typeName = extractAfter(typeName, asManyOfPattern(wildcardPattern + "/"));
            end
            if isKey(obj.PagesByType, typeName)
                result = obj.PagesByType(char(typeName));
            else
                result = {};
            end
        end

        function result = getInstance(obj, identifier, varargin)
            obj.RequestedIdentifiers(end+1) = identifier;
            obj.refuseSingleInstanceRead(identifier)
            result = obj.getNode(identifier);
        end

        function [result, missingIds] = getInstancesBulk(obj, identifiers, varargin)
            obj.RequestedIdentifiers = [obj.RequestedIdentifiers, reshape(string(identifiers), 1, [])];
            options = struct(varargin{2:end});
            if isfield(options, "RawOutput") && options.RawOutput
                % The response text: one entry per recorded identifier
                entries = containers.Map();
                for identifier = reshape(identifiers, 1, [])
                    kgIRI = toKgIRI(identifier);
                    if isKey(obj.NodesById, kgIRI)
                        entries(char(identifier)) = struct('data', obj.NodesById(kgIRI));
                    end
                end
                result = ['{"data":', jsonencode(entries), '}'];
                missingIds = string.empty(1, 0);
                return
            end
            if isscalar(identifiers)
                obj.refuseSingleInstanceRead(identifiers)
                result = obj.getNode(identifiers);
                missingIds = string.empty(1, 0);
                return
            end
            kgIRIs = cellfun(@toKgIRI, cellstr(identifiers), 'UniformOutput', false);
            isRecorded = isKey(obj.NodesById, kgIRIs);
            result = values(obj.NodesById, kgIRIs(isRecorded));
            missingIds = string(kgIRIs(~isRecorded));
        end

        function n = numNodes(obj)
        % numNodes - How many distinct nodes the recording holds
            n = obj.NodesById.Count;
        end

        function identifiers = listNodeIdentifiers(obj)
        % listNodeIdentifiers - KG IRIs of the distinct nodes the recording holds
            identifiers = reshape(string(keys(obj.NodesById)), 1, []);
        end
    end

    methods (Access = private)
        function refuseSingleInstanceRead(obj, identifier)
            if obj.RefusesSingleInstanceReads
                error('EBRAINS:KG_API:getInstance:Forbidden', ...
                    'Reading "%s" by GET /instances/{id} needs curator rights.', identifier)
            end
        end

        function result = getNode(obj, identifier)
            kgIRI = toKgIRI(identifier);
            if ~isKey(obj.NodesById, kgIRI)
                error('EBRAINS:KG_API:getInstance:NotFound', ...
                    'The recording holds no instance with the identifier "%s".', kgIRI)
            end
            result = obj.NodesById(kgIRI);
        end

        function loadRecording(obj)
            requests = readtable(fullfile(obj.RecordingFolder, "requests.csv"), ...
                'TextType', 'string', 'Delimiter', ',');
            labels = requests.label;
            isListPage = startsWith(labels, "instances_") & requests.bodyFile ~= "";

            for i = reshape(find(isListPage), 1, [])
                typeName = extractBetween(labels(i), "instances_", "_from");
                body = jsondecode(fileread(fullfile(obj.RecordingFolder, requests.bodyFile(i))));
                if ~isfield(body, 'data') || isempty(body.data)
                    continue
                end
                nodes = body.data;
                if ~iscell(nodes)
                    nodes = num2cell(nodes);
                end
                nodes = reshape(nodes, 1, []);

                if isKey(obj.PagesByType, typeName)
                    obj.PagesByType(char(typeName)) = [obj.PagesByType(char(typeName)), nodes];
                else
                    obj.PagesByType(char(typeName)) = nodes;
                    obj.TypeNames(end+1) = typeName;
                end
                for j = 1:numel(nodes)
                    if isfield(nodes{j}, 'x_id')
                        obj.NodesById(char(nodes{j}.x_id)) = nodes{j};
                    end
                end
            end
        end
    end
end

function kgIRI = toKgIRI(identifier)
    kgIRI = string(identifier);
    if ~startsWith(kgIRI, "https://")
        kgIRI = omkg.internal.constants.KgInstanceIRIPrefix + "/" + kgIRI;
    end
    kgIRI = char(kgIRI);
end
