classdef KGIntancesAPIMockClient < ebrains.kg.api.InstancesClient
% KGIntancesAPIMockClient - Comprehensive mock for all KG API endpoints
%
% This mock supports all EBRAINS KG API methods used across the toolbox:
% - listInstances (for kglist and kgcount)
% - getInstance (for kgpull)
% - createNewInstance, createNewInstanceWithId, updateInstance, replaceInstance (for kgsave)
% - deleteInstance (for kgdelete, kgdeleteById)
% - releaseInstance, unreleaseInstance, getReleaseStatus (for omkg.curation.release,
%   omkg.curation.unrelease, omkg.curation.releaseStatus)
% - moveInstance (for omkg.curation.move)
% - getInstancesBulk (for kgpull link resolution)
%
% Testing Methods:
% - wasCalledWithOption(method, option, value) - checks all parameter groups
% - wasCalledWithOptionalParam(method, param, value) - checks optionalParams only
% - wasCalledWithRequiredParam(method, param, value) - checks requiredParams only

    properties
        % Response data for different methods
        ListResponse = []

        % When true, ListResponse stands for the complete result set of a
        % type and listInstances returns the slice a paged request (from,
        % size) asks for, at most ListPageSizeCap long, the way a server
        % that caps the page size would. Off by default: most tests want
        % the same list back for every call.
        PagedListResponse = false
        ListPageSizeCap = Inf
        ListTypesResponse = []
        InstanceResponse = []
        BulkResponse = []
        CreateResponse = []
        UpdateResponse = []
        ReplaceResponse = []
        DeleteResponse = []

        % Release status returned by getReleaseStatus, one per call in
        % order; the last one repeats
        ReleaseStatusResponses = "RELEASED"

        % Stages in which getInstancesBulk with RawOutput finds no instance
        MissingInStages = ebrains.kg.enum.KGStage.empty

        % Error simulation
        ErrorToThrow = []
        MethodsToError = string.empty()
        % Errors thrown only for one identifier, set with setErrorFor
        IdentifierErrors = struct('method', {}, 'identifier', {}, 'error', {})

        % Call tracking
        Calls = struct('method', {}, 'timestamp', {}, 'args', {}, 'options', {})

        % Behavior configuration
        SimulateNetworkDelay = false
        NetworkDelaySeconds = 0.1
    end

    methods
        function obj = KGIntancesAPIMockClient()
            % Initialize with empty responses
            obj.clearResponses();
        end

        %% Response Configuration Methods
        function setListResponse(obj, response)
            obj.ListResponse = response;
            obj.PagedListResponse = false;
        end

        function setPagedListResponse(obj, response, options)
            % setPagedListResponse - Serve a response one page at a time
            %
            %   Name-Value Arguments:
            %     PageSizeCap - Largest page the mock server will return,
            %                   whatever size a request asks for. Default: Inf.
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                response
                options.PageSizeCap (1,1) double {mustBePositive} = Inf
            end
            obj.ListResponse = response;
            obj.PagedListResponse = true;
            obj.ListPageSizeCap = options.PageSizeCap;
        end

        function setListTypesResponse(obj, response)
            obj.ListTypesResponse = response;
        end

        function setInstanceResponse(obj, response)
            obj.InstanceResponse = response;
        end

        function setBulkResponse(obj, response)
            obj.BulkResponse = response;
        end

        function setCreateResponse(obj, response)
            obj.CreateResponse = response;
        end

        function setUpdateResponse(obj, response)
            obj.UpdateResponse = response;
        end

        function setReplaceResponse(obj, response)
            obj.ReplaceResponse = response;
        end

        function setDeleteResponse(obj, response)
            obj.DeleteResponse = response;
        end

        function clearResponses(obj)
            obj.ListResponse = [];
            obj.PagedListResponse = false;
            obj.ListPageSizeCap = Inf;
            obj.ListTypesResponse = [];
            obj.InstanceResponse = [];
            obj.BulkResponse = [];
            obj.CreateResponse = [];
            obj.UpdateResponse = [];
            obj.ReplaceResponse = [];
            obj.DeleteResponse = [];
        end

        %% Error Simulation Methods
        function setError(obj, methodName, errorMsg)
            % Set an error to be thrown for specific method calls
            if nargin < 3
                errorMsg = methodName; % If only one arg, apply to all methods
                methodName = "all";
            end
            obj.ErrorToThrow = errorMsg;
            if methodName == "all"
                obj.MethodsToError = ["listInstances", "getInstance", "createNewInstance", ...
                                     "createNewInstanceWithId", "updateInstance", "replaceInstance", ...
                                     "deleteInstance", "getInstancesBulk"];
            else
                obj.MethodsToError = [obj.MethodsToError, methodName];
            end
        end

        function setErrorFor(obj, methodName, identifier, exception)
            % setErrorFor - Throw an error from a method for one identifier only
            %   Supported by unreleaseInstance.
            obj.IdentifierErrors(end+1) = struct('method', string(methodName), ...
                'identifier', string(identifier), 'error', exception);
        end

        function clearErrors(obj)
            obj.ErrorToThrow = [];
            obj.MethodsToError = string.empty();
            obj.IdentifierErrors(:) = [];
        end

        %% KG API Method Implementations
        function result = listInstances(obj, type, requiredParams, optionalParams, serverOptions, responseOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                type  (1,1) string
                requiredParams.stage (1,1) ebrains.kg.enum.KGStage = "RELEASED"
                requiredParams.space (1,1) string = ""
                optionalParams.?ebrains.kg.query.ReturnOptions
                optionalParams.searchByLabel          string
                optionalParams.filterProperty         string
                optionalParams.filterValue
                optionalParams.from                   uint64
                optionalParams.size                   uint64
                optionalParams.returnTotalResults     logical
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
                responseOptions.RawOutput (1,1) logical = false
            end

            obj.recordCall('listInstances', {type}, struct('requiredParams', requiredParams, 'optionalParams', optionalParams, 'serverOptions', serverOptions, 'RawOutput', responseOptions.RawOutput));
            obj.checkForError('listInstances');
            obj.simulateDelay();

            if obj.PagedListResponse
                result = obj.selectPage(obj.ListResponse, optionalParams);
            else
                result = obj.ListResponse;
            end

            if responseOptions.RawOutput
                % The response text, with the number of nodes in
                % ListResponse as the total the KG reports
                result = sprintf('{"data":%s,"total":%d}', ...
                    jsonencode(reshape(result, 1, [])), numel(obj.ListResponse));
            end
        end

        function result = getInstance(obj, identifier, stage, optionalParams, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifier string
                stage (1,:) ebrains.kg.enum.KGStage {mustBeNonempty} = "RELEASED"
                optionalParams.?ebrains.kg.query.ReturnOptions
                optionalParams.returnIncomingLinks logical
                optionalParams.incomingLinksPageSize int64
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('getInstance', {identifier}, struct('stage', stage, 'optionalParams', optionalParams, 'serverOptions', serverOptions));
            obj.checkForError('getInstance');
            obj.simulateDelay();

            result = obj.InstanceResponse;
            if isempty(result)
                error('EBRAINS:KG:InstanceNotFound', 'Instance not found: %s', identifier);
            end
        end

        function result = createNewInstance(obj, payloadJson, requiredParams, optionalParams, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                payloadJson       (1,1) string {mustBeNonzeroLengthText}
                requiredParams.space                  (1,1) string {mustBeNonzeroLengthText} = "dataset"
                optionalParams.?ebrains.kg.query.ReturnOptions
                optionalParams.returnIncomingLinks    logical
                optionalParams.incomingLinksPageSize  int64
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('createNewInstance', {payloadJson}, struct('requiredParams', requiredParams, 'optionalParams', optionalParams, 'serverOptions', serverOptions));
            obj.checkForError('createNewInstance');
            obj.simulateDelay();

            result = obj.CreateResponse;
            if isempty(result)
                % Generate a default response
                result = struct();
                result.data = struct();
                result.data.x_id = "generated-" + string(java.util.UUID.randomUUID());
            end
        end

        function result = createNewInstanceWithId(obj, identifier, payloadJson, requiredParams, optionalParams, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifier (1,1) string
                payloadJson       (1,1) string {mustBeNonzeroLengthText}
                requiredParams.space                  (1,1) string {mustBeNonzeroLengthText} = "dataset"
                optionalParams.?ebrains.kg.query.ReturnOptions
                optionalParams.returnIncomingLinks    logical
                optionalParams.incomingLinksPageSize  int64
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('createNewInstanceWithId', {identifier, payloadJson}, struct('requiredParams', requiredParams, 'optionalParams', optionalParams, 'serverOptions', serverOptions));
            obj.checkForError('createNewInstanceWithId');
            obj.simulateDelay();

            result = obj.CreateResponse;
            if isempty(result)
                % The KG answers with the full KG IRI of the new instance
                result = struct();
                result.data = struct();
                result.data.x_id = omkg.internal.constants.KgInstanceIRIPrefix + "/" + identifier;
            end
        end

        function result = updateInstance(obj, identifier, payloadJson, optionalParams, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifier string
                payloadJson       (1,1) string {mustBeNonzeroLengthText}
                optionalParams.?ebrains.kg.query.ReturnOptions
                optionalParams.returnIncomingLinks logical
                optionalParams.incomingLinksPageSize int64
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('updateInstance', {identifier, payloadJson}, struct('optionalParams', optionalParams, 'serverOptions', serverOptions));
            obj.checkForError('updateInstance');
            obj.simulateDelay();

            result = obj.UpdateResponse;
        end

        function result = replaceInstance(obj, identifier, payloadJson, optionalParams, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifier string
                payloadJson       (1,1) string {mustBeNonzeroLengthText}
                optionalParams.?ebrains.kg.query.ReturnOptions
                optionalParams.returnIncomingLinks logical
                optionalParams.incomingLinksPageSize int64
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('replaceInstance', {identifier, payloadJson}, struct('optionalParams', optionalParams, 'serverOptions', serverOptions));
            obj.checkForError('replaceInstance');
            obj.simulateDelay();

            result = obj.ReplaceResponse;
        end

        function result = deleteInstance(obj, identifier, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifier string
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('deleteInstance', {identifier}, struct('serverOptions', serverOptions));
            obj.checkForError('deleteInstance');
            obj.simulateDelay();

            result = obj.DeleteResponse;
        end

        function result = moveInstance(obj, identifier, space, optionalParams, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifier (1,1) string
                space (1,1) string {mustBeNonzeroLengthText}
                optionalParams.?ebrains.kg.query.ReturnOptions
                optionalParams.returnIncomingLinks logical
                optionalParams.incomingLinksPageSize int64
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('moveInstance', {identifier, space}, struct('optionalParams', optionalParams, 'serverOptions', serverOptions));
            obj.checkForError('moveInstance');
            result = [];
        end

        function result = releaseInstance(obj, identifier, optionalParams, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifier (1,1) string
                optionalParams.revision string
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('releaseInstance', {identifier}, struct('optionalParams', optionalParams, 'serverOptions', serverOptions));
            obj.checkForError('releaseInstance');
            result = [];
        end

        function unreleaseInstance(obj, identifier, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifier (1,1) string
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('unreleaseInstance', {identifier}, struct('serverOptions', serverOptions));
            obj.checkForError('unreleaseInstance');
            isSet = string({obj.IdentifierErrors.method}) == "unreleaseInstance" ...
                & string({obj.IdentifierErrors.identifier}) == identifier;
            if any(isSet)
                throw(obj.IdentifierErrors(find(isSet, 1)).error)
            end
        end

        function result = getReleaseStatus(obj, identifier, requiredParams, serverOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifier (1,1) string
                requiredParams.releaseTreeScope ebrains.kg.enum.ReleaseTreeScope = "TOP_INSTANCE_ONLY"
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
            end

            obj.recordCall('getReleaseStatus', {identifier}, struct('requiredParams', requiredParams, 'serverOptions', serverOptions));
            obj.checkForError('getReleaseStatus');
            callIndex = obj.getCallCount('getReleaseStatus');
            result = char(obj.ReleaseStatusResponses(min(callIndex, end)));
        end

        function result = getInstancesBulk(obj, identifiers, stage, optionalParams, serverOptions, responseOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                identifiers (1,:) string
                stage (1,:) ebrains.kg.enum.KGStage {mustBeNonempty} = "RELEASED"
                optionalParams.?ebrains.kg.query.ReturnOptions
                optionalParams.returnIncomingLinks logical
                optionalParams.incomingLinksPageSize int64
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod"
                responseOptions.RawOutput (1,1) logical = false
            end

            obj.recordCall('getInstancesBulk', {identifiers, stage}, struct('optionalParams', optionalParams, 'serverOptions', serverOptions, 'RawOutput', responseOptions.RawOutput));
            obj.checkForError('getInstancesBulk');
            obj.simulateDelay();

            if responseOptions.RawOutput
                % The response text of one stage: one entry per identifier,
                % holding the node of BulkResponse with that identifier, or
                % else InstanceResponse, unless the stage is listed in
                % MissingInStages.
                entries = containers.Map();
                node = obj.findBulkNode(identifiers(1));
                if isempty(node)
                    node = obj.InstanceResponse;
                end
                if ~isempty(node) && ~any(obj.MissingInStages == stage)
                    entries(char(identifiers(1))) = struct('data', node);
                end
                result = ['{"data":', jsonencode(entries), '}'];
                return
            end

            result = obj.BulkResponse;
        end

        function result = listTypes(obj, requiredParams, optionalParams, serverOptions)
            % listTypes - Mock implementation of listTypes for registry testing
            arguments
                obj (1,1) omkg.test.helper.mock.KGIntancesAPIMockClient
                requiredParams.stage (1,1) string = "RELEASED"
                requiredParams.space (1,1) string = "controlled"
                optionalParams.withProperties logical = false
                serverOptions.Server (1,1) string = "PROD"
            end

            obj.recordCall('listTypes', {}, struct('requiredParams', requiredParams, 'optionalParams', optionalParams, 'serverOptions', serverOptions));
            obj.checkForError('listTypes');
            obj.simulateDelay();

            if isempty(obj.ListTypesResponse)
                % Return default controlled term types for testing
                result = {
                    struct('http___schema_org_identifier', 'https://openminds.ebrains.eu/controlledTerms/Species')
                    struct('http___schema_org_identifier', 'https://openminds.ebrains.eu/controlledTerms/Technique')
                };
            else
                result = obj.ListTypesResponse;
            end
        end

        %% Helper Methods for Registry Testing
        function addNewType(obj, typeIri)
            % addNewType - Add a new type to the mock response (for testing new type detection)
            if isempty(obj.ListTypesResponse)
                obj.ListTypesResponse = obj.listTypes();
            end

            newType = struct('http___schema_org_identifier', typeIri);
            obj.ListTypesResponse{end+1} = newType;
        end

        %% Call Tracking and Verification Methods
        function recordCall(obj, methodName, args, options)
            if nargin < 4
                options = struct();
            end

            call = struct();
            call.method = methodName;
            call.timestamp = datetime('now');
            call.args = args;
            call.options = options;

            obj.Calls(end+1) = call;
        end

        function calls = getCallsFor(obj, methodName)
            if isempty(obj.Calls)
                calls = [];
            else
                calls = obj.Calls(strcmp({obj.Calls.method}, methodName));
            end
        end

        function call = getLastCallFor(obj, methodName)
            calls = obj.getCallsFor(methodName);
            if ~isempty(calls)
                call = calls(end);
            else
                call = [];
            end
        end

        function tf = wasCalledWith(obj, methodName, argIndex, expectedValue)
            % Check if method was called with specific argument value
            calls = obj.getCallsFor(methodName);
            tf = false;
            for i = 1:length(calls)
                if length(calls(i).args) >= argIndex
                    if isequal(calls(i).args{argIndex}, expectedValue)
                        tf = true;
                        return;
                    end
                end
            end
        end

        function tf = wasCalledWithOption(obj, methodName, optionName, expectedValue)
            % Check if method was called with specific option value
            % Searches through requiredParams, optionalParams, and serverOptions
            calls = obj.getCallsFor(methodName);
            tf = false;
            for i = 1:length(calls)
                % Check in all parameter groups
                paramGroups = {'requiredParams', 'optionalParams', 'serverOptions'};
                for groupIdx = 1:length(paramGroups)
                    groupName = paramGroups{groupIdx};
                    if isfield(calls(i).options, groupName)
                        paramGroup = calls(i).options.(groupName);
                        if isfield(paramGroup, optionName)
                            if isequal(paramGroup.(optionName), expectedValue)
                                tf = true;
                                return;
                            end
                        end
                    end
                end
            end
        end

        function tf = wasCalledWithOptionalParam(obj, methodName, paramName, expectedValue)
            % Convenience method to check optionalParams specifically
            calls = obj.getCallsFor(methodName);
            tf = false;
            for i = 1:length(calls)
                if isfield(calls(i).options, 'optionalParams')
                    optionalParams = calls(i).options.optionalParams;
                    if isfield(optionalParams, paramName)
                        if isequal(optionalParams.(paramName), expectedValue)
                            tf = true;
                            return;
                        end
                    end
                end
            end
        end

        function tf = wasCalledWithRequiredParam(obj, methodName, paramName, expectedValue)
            % Convenience method to check requiredParams specifically
            calls = obj.getCallsFor(methodName);
            tf = false;
            for i = 1:length(calls)
                if isfield(calls(i).options, 'requiredParams')
                    requiredParams = calls(i).options.requiredParams;
                    if isfield(requiredParams, paramName)
                        if isequal(requiredParams.(paramName), expectedValue)
                            tf = true;
                            return;
                        end
                    end
                end
            end
        end

        function count = getCallCount(obj, methodName)
            if nargin < 2
                count = length(obj.Calls);
            else
                count = length(obj.getCallsFor(methodName));
            end
        end

        function count = countRequestsFor(obj, identifier)
            % countRequestsFor - Number of getInstance and getInstancesBulk calls that ask for identifier
            uuid = omkg.internal.util.getIdentifierUUID(identifier);
            calls = [obj.getCallsFor('getInstance'), obj.getCallsFor('getInstancesBulk')];
            count = sum(arrayfun(@(call) any(endsWith(string(call.args{1}), uuid)), calls));
        end

        function count = countBulkCalls(obj, rawOutput)
            % countBulkCalls - Number of getInstancesBulk calls with the given RawOutput
            %
            % kgpull reads a single requested identifier with
            % RawOutput=true, one call per stage, and several identifiers
            % and linked instances with RawOutput=false.
            calls = obj.getCallsFor('getInstancesBulk');
            count = sum(arrayfun(@(call) call.options.RawOutput == rawOutput, calls));
        end

        function clearCalls(obj)
            obj.Calls = struct('method', {}, 'timestamp', {}, 'args', {}, 'options', {});
        end

        %% Test Helper Methods
        function setupDefaultResponses(obj)
            % Set up reasonable default responses for testing

            % Default list response
            obj.setListResponse({obj.createMockInstance()});

            % Default instance response
            obj.setInstanceResponse(obj.createMockKgNode());

            % Default bulk response
            obj.setBulkResponse({obj.createMockInstance(), obj.createMockInstance()});

            % Default create response
            createResp = struct();
            createResp.data = struct();
            createResp.data.x_id = "mock-created-id";
            obj.setCreateResponse(createResp);
        end

        function instance = createMockInstance(~, type)
            if nargin < 2
                type = "Person";
            end

            instance = struct();
            uuid = "mock-" + lower(type) + "-" + string(randi(1000));
            instance.x_id = "https://kg.ebrains.eu/api/instances/" + uuid;
            instance.x_type = "https://openminds.ebrains.eu/core/" + type;

            switch type
                case "Person"
                    instance.givenName = "Mock";
                    instance.familyName = "Person";
                case "Dataset"
                    instance.shortName = "Mock Dataset";
                    instance.description = "A mock dataset for testing";
                otherwise
                    % todo: this is not general!
                    instance.shortName = "Mock " + type;
            end
        end

        function kgNode = createMockKgNode(obj)
            kgNode = obj.createMockInstance("Person");
        end

        %% Private Helper Methods
    end

    methods (Access = private)
        function page = selectPage(obj, list, optionalParams)
            % selectPage - The slice of the full list a paged request asks for
            %
            %   Like kg-core, a request without size gets the whole list,
            %   whatever its from: kg-core applies from and size together,
            %   as one LIMIT clause, and only when size is given.
            if ~iscell(list)
                list = num2cell(list);
            end
            list = reshape(list, 1, []);

            from = 0;
            pageSize = numel(list);
            if isfield(optionalParams, 'size')
                pageSize = double(optionalParams.size);
                if isfield(optionalParams, 'from')
                    from = double(optionalParams.from);
                end
            end
            pageSize = min(pageSize, obj.ListPageSizeCap);

            first = from + 1;
            last = min(from + pageSize, numel(list));
            if first > numel(list)
                page = cell(1, 0);
            else
                page = list(first:last);
            end
        end

        function node = findBulkNode(obj, identifier)
            % findBulkNode - The node of BulkResponse whose @id ends with the identifier's UUID, or []
            node = [];
            uuid = omkg.internal.util.getIdentifierUUID(identifier);
            nodes = obj.BulkResponse;
            if ~iscell(nodes)
                nodes = num2cell(nodes);
            end
            for i = 1:numel(nodes)
                if isstruct(nodes{i}) && isfield(nodes{i}, 'x_id') && endsWith(string(nodes{i}.x_id), uuid)
                    node = nodes{i};
                    return
                end
            end
        end

        function checkForError(obj, methodName)
            if ~isempty(obj.ErrorToThrow) && (isempty(obj.MethodsToError) || any(obj.MethodsToError == methodName))
                throw(obj.ErrorToThrow);
            end
        end

        function simulateDelay(obj)
            if obj.SimulateNetworkDelay
                pause(obj.NetworkDelaySeconds);
            end
        end
    end
end
