classdef KGQueriesMockClient < ebrains.kg.api.QueriesClient
% KGQueriesMockClient - KG query API client that answers from set responses
%
%   runDynamicQuery records each query and returns the next response
%   queued with addQueryResponse, or no results when the queue is empty.
%   A response is the data array of a query result as the real client
%   returns it: a struct array with one element per matching instance,
%   each with the field x_id (the decoded "@id").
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
            if isempty(obj.Responses)
                result = [];
            else
                result = obj.Responses{1};
                obj.Responses(1) = [];
            end
        end
    end
end
