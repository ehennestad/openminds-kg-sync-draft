classdef KGQueriesMockClient < ebrains.kg.api.QueriesClient
% KGQueriesMockClient - KG query API client that answers from set responses
%
%   saveQuery records each query it is given in SavedQueries, or throws
%   the error set with setSaveQueryError for as many calls as it says. A
%   failed save removes the stored query under its identifier, as the KG
%   holds nothing there after kgsavequery deletes it, unless the error was
%   set with StoredAnyway=true, for a save the KG carried out before the
%   error.
%
%   getQuery answers for the queries added with addStoredQuery and, like
%   the real client, throws EBRAINS:KG_API:getQuery:NotFound for any other
%   identifier. A stored query holds its "@id", its "@type", its space and
%   a query "meta" member, under full IRIs as the KG returns them, and any
%   members given to addStoredQuery.
%
%   runDynamicQuery and runQueryById record each query and return the next
%   response queued with addQueryResponse, or no results when the queue is
%   empty. A response is the data array of a query result as the real
%   client returns it: a struct array or cell array with one element per
%   result, each with the field x_id (the decoded "@id").
%
%   Example:
%       client = omkg.test.helper.mock.KGQueriesMockClient();
%       client.addQueryResponse(struct('x_id', "https://kg.ebrains.eu/api/instances/<uuid>"));
%       kgsave(person, QueryClient=client);

    properties (SetAccess = private)
        % The queries run so far, as JSON text, in order
        Queries (1,:) string = string.empty(1, 0)

        % The name-value arguments of each runDynamicQuery call, in order
        QueryOptions (1,:) cell = {}

        % The identifiers given to runQueryById so far, in order
        QueryIds (1,:) string = string.empty(1, 0)

        % The name-value arguments of each runQueryById call, in order
        QueryByIdOptions (1,:) cell = {}

        % One element per saveQuery call, in order: struct with fields
        % Identifier, Payload and Options (the name-value arguments)
        SavedQueries (1,:) struct = struct('Identifier', {}, 'Payload', {}, 'Options', {})
    end

    properties (Access = private)
        Responses (1,:) cell = {}

        % UUIDs of the queries getQuery finds, and the "data" object of
        % each, as JSON text
        StoredQueryUUIDs (1,:) string = string.empty(1, 0)
        StoredQueryTexts (1,:) string = string.empty(1, 0)

        SaveQueryError = MException.empty
        NumSaveQueryErrors (1,1) double = 0
        SaveQueryStoredAnyway (1,1) logical = false
    end

    methods
        function addQueryResponse(obj, response)
            obj.Responses{end+1} = response;
        end

        function result = runDynamicQuery(obj, jsonldPayload, varargin)
            obj.Queries(end+1) = string(jsonldPayload);
            obj.QueryOptions{end+1} = varargin;
            result = obj.nextResponse();
        end

        function addStoredQuery(obj, uuid, space, options)
            % addStoredQuery - Store a query that getQuery returns
            %
            %   Name-Value Arguments:
            %     OtherTypes - Types the record has besides the query type
            %     Members - Further members of the record, as JSON text
            %               such as '"key":"value"'
            arguments
                obj (1,1) omkg.test.helper.mock.KGQueriesMockClient
                uuid (1,1) string
                space (1,1) string
                options.OtherTypes (1,:) string = string.empty(1, 0)
                options.Members (1,1) string = ""
            end
            types = ["https://core.kg.ebrains.eu/vocab/meta/type/Query", options.OtherTypes];
            text = sprintf(['{"@id":"%s/%s","@type":%s,' ...
                '"https://core.kg.ebrains.eu/vocab/meta/space":"%s",' ...
                '"https://core.kg.ebrains.eu/vocab/query/meta":{"https://core.kg.ebrains.eu/vocab/query/name":"stored"}'], ...
                omkg.internal.constants.KgInstanceIRIPrefix, uuid, jsonencode(cellstr(types)), space);
            if options.Members ~= ""
                text = text + "," + options.Members;
            end
            obj.StoredQueryUUIDs(end+1) = uuid;
            obj.StoredQueryTexts(end+1) = text + "}";
        end

        function setSaveQueryError(obj, exception, numCalls, options)
            % setSaveQueryError - Throw exception from the next numCalls saveQuery calls
            arguments
                obj (1,1) omkg.test.helper.mock.KGQueriesMockClient
                exception (1,1) MException
                numCalls (1,1) double = Inf
                options.StoredAnyway (1,1) logical = false
            end
            obj.SaveQueryError = exception;
            obj.NumSaveQueryErrors = numCalls;
            obj.SaveQueryStoredAnyway = options.StoredAnyway;
        end

        function result = getQuery(obj, identifier, serverOptions, responseOptions)
            arguments
                obj (1,1) omkg.test.helper.mock.KGQueriesMockClient
                identifier (1,1) string
                serverOptions.Server (1,1) ebrains.kg.enum.KGServer = "prod" %#ok<INUSA>
                responseOptions.RawOutput (1,1) logical = false
            end
            isStored = obj.StoredQueryUUIDs == identifier;
            if ~any(isStored)
                error("EBRAINS:KG_API:getQuery:NotFound", "Query %s not found.", identifier)
            end
            text = '{"data":' + obj.StoredQueryTexts(isStored) + ',"message":null}';
            if responseOptions.RawOutput
                result = char(text);
            else
                result = jsondecode(text).data;
            end
        end

        function result = saveQuery(obj, identifier, jsonldPayload, varargin)
            if obj.NumSaveQueryErrors > 0
                obj.NumSaveQueryErrors = obj.NumSaveQueryErrors - 1;
                if ~obj.SaveQueryStoredAnyway
                    isStored = obj.StoredQueryUUIDs == string(identifier);
                    obj.StoredQueryUUIDs(isStored) = [];
                    obj.StoredQueryTexts(isStored) = [];
                end
                throw(obj.SaveQueryError)
            end
            obj.SavedQueries(end+1) = struct('Identifier', string(identifier), ...
                'Payload', string(jsonldPayload), 'Options', {varargin});
            result = struct();
        end

        function result = runQueryById(obj, queryId, varargin)
            obj.QueryIds(end+1) = string(queryId);
            obj.QueryByIdOptions{end+1} = varargin;
            result = obj.nextResponse();
        end
    end

    methods (Access = private)
        function result = nextResponse(obj)
            if isempty(obj.Responses)
                result = [];
            else
                result = obj.Responses{1};
                obj.Responses(1) = [];
            end
        end
    end
end
