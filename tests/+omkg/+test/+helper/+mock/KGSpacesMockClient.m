classdef KGSpacesMockClient < ebrains.kg.api.SpacesClient
% KGSpacesMockClient - KG space API client that answers from set pages
%
%   listSpaces records the name-value arguments of each call and returns
%   the next page queued with addPage, or no spaces when the queue is
%   empty. A page is the data array of a listSpaces response as the real
%   client returns it, decoded by jsondecode: a struct array or cell
%   array with one element per space, with the fields
%   http___schema_org_name and, when permissions are requested,
%   https___core_kg_ebrains_eu_vocab_meta_permissions.

    properties (SetAccess = private)
        % The name-value arguments of each listSpaces call, in order
        CallOptions (1,:) cell = {}
    end

    properties (Access = private)
        Pages (1,:) cell = {}
    end

    methods
        function addPage(obj, page)
            obj.Pages{end+1} = page;
        end

        function result = listSpaces(obj, varargin)
            obj.CallOptions{end+1} = varargin;
            if isempty(obj.Pages)
                result = [];
            else
                result = obj.Pages{1};
                obj.Pages(1) = [];
            end
        end
    end
end
