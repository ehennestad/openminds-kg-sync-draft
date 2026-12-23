classdef KGQueriesMockClient < ebrains.kg.api.QueriesClient
% KGQueriesMockClient - KG query API client that answers from set responses
%
%   saveQuery records each query it is given in SavedQueries, or throws
%   the error set with setSaveQueryError.
%
%   getQuery answers for the queries added with addStoredQuery and, like
%   the real client, throws EBRAINS:KG_API:getQuery:NotFound for any other
%   identifier. The stored query holds only its "@id" and its space.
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

        % UUIDs and spaces of the queries getQuery finds
        StoredQueryUUIDs (1,:) string = string.empty(1, 0)
        StoredQuerySpaces (1,:) string = string.empty(1, 0)

        SaveQueryError = MException.empty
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

        function addStoredQuery(obj, uuid, space)
            obj.StoredQueryUUIDs(end+1) = uuid;
            obj.StoredQuerySpaces(end+1) = space;
        end

        function setSaveQueryError(obj, exception)
            obj.SaveQueryError = exception;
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
            % The KG answers in normalized JSON-LD, so the space is under
            % its full IRI.
            text = sprintf('{"data":{"@id":"%s/%s","https://core.kg.ebrains.eu/vocab/meta/space":"%s"}}', ...
                omkg.internal.constants.KgInstanceIRIPrefix, identifier, obj.StoredQuerySpaces(isStored));
            if responseOptions.RawOutput
                result = text;
            else
                result = jsondecode(text).data;
            end
        end

        function result = saveQuery(obj, identifier, jsonldPayload, varargin)
            if ~isempty(obj.SaveQueryError)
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
