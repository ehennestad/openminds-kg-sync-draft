classdef KGQueriesMockClient < ebrains.kg.api.QueriesClient
% KGQueriesMockClient - KG query API client that answers from set responses
%
%   saveQuery records each query it is given in SavedQueries.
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

        function result = saveQuery(obj, identifier, jsonldPayload, varargin)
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
