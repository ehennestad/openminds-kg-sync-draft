function [results, nextPage] = kgquery(query, options)
% KGQUERY Run a KG query and return its results as openMINDS instances
%
% Syntax:
%   results = kgquery(query)
%   [results, nextPage] = kgquery(query, Name=Value)
%
% Description:
%   Runs a query of the EBRAINS Knowledge Graph and returns one page of
%   its results. query is either the identifier of a query stored in the
%   KG, or the JSON text of a query specification, which is run without
%   being stored.
%
%   By default each result is read as an openMINDS instance, which needs
%   results in instance shape: each has "@id" and "@type", and names
%   every other property by its openMINDS property IRI, as a query does
%   whose propertyName for each property is its path. Nested structures
%   are read as embedded instances, or as links when they hold only an
%   "@id". Values openMINDS does not accept are changed or dropped, and
%   results that cannot be read are left out; both are reported, as for
%   kgpull. Set AsOpenMINDS to false for any other query, to get the
%   results as the KG returns them.
%
% Input Arguments:
%   query - The UUID or KG IRI of a stored query, or the JSON text of a
%       query specification (text that starts with "{")
%       Type: string
%
% Name-Value Arguments:
%   Parameters - Values of the query's own filter parameters: a struct
%       whose field names are the parameter names the query's filters
%       declare. Default: no parameter values.
%
%   Stage - Stage to query: "RELEASED" (default) or "IN_PROGRESS"
%
%   Spaces - KG spaces to restrict the results to. Default: every space
%       the user can read.
%
%   From - Offset of the first result. Default: 0
%
%   Size - Most results to return. Default: 100. A size is always sent,
%       because the KG returns every result and ignores the offset of a
%       request without one.
%
%   AsOpenMINDS - Whether to read the results as openMINDS instances.
%       Default: true
%
%   Server - KG server. Default: the "DefaultServer" preference.
%
%   Client - KG query API client. Default: a new QueriesClient. Tests pass
%       a mock client here.
%
% Output Arguments:
%   results - The results on this page. With AsOpenMINDS true: an array of
%       openMINDS instances when they are all of one type, otherwise a
%       cell array of them; an empty cell array when the query has no
%       more results. With AsOpenMINDS false: the data array of the KG
%       response, decoded by jsondecode.
%   nextPage - Function handle that returns the next page with the same
%       options. The offset advances by the number of results the KG
%       returned on this page, including any that could not be read.
%
% Errors:
%   OMKG:kgquery:NotInstanceShaped - AsOpenMINDS is true and a result has
%       no "@id" or no "@type".
%
% Example:
%   % A stored query whose results are datasets in instance shape
%   [datasets, nextPage] = kgquery("<query UUID>", Size=50);
%   while ~isempty(datasets)
%       % ... process datasets ...
%       [datasets, nextPage] = nextPage();
%   end
%
%   % A query that returns a projection, not instances
%   rows = kgquery("<query UUID>", AsOpenMINDS=false);
%
% See also: kgsavequery, kglist, kgpull

    arguments
        query (1,1) string {mustBeNonzeroLengthText}
        options.Parameters (1,1) struct = struct()
        options.Stage (1,1) ebrains.kg.enum.KGStage = "RELEASED"
        options.Spaces (1,:) string = string.empty(1, 0)
        options.From (1,1) uint64 = 0
        options.Size (1,1) uint64 {mustBePositive} = 100
        options.AsOpenMINDS (1,1) logical = true
        options.Server (1,1) ebrains.kg.enum.KGServer = omkg.getpref("DefaultServer")
        options.Client (1,1) ebrains.kg.api.QueriesClient = ebrains.kg.api.QueriesClient()
    end

    omkg.internal.checkEnvironment()

    request = {"stage", options.Stage, "from", options.From, "size", options.Size, ...
        "QueryParameters", options.Parameters, "Server", options.Server};
    if ~isempty(options.Spaces)
        request = [request, {"restrictToSpaces", options.Spaces}];
    end

    if startsWith(strtrim(query), "{")
        data = options.Client.runDynamicQuery(query, request{:});
    else
        omkg.internal.validator.mustBeValidKGIdentifier(query)
        data = options.Client.runQueryById(query, request{:});
    end

    nextOptions = options;
    nextOptions.From = options.From + numel(data);
    nextArgs = namedargs2cell(nextOptions);
    nextPage = @() kgquery(query, nextArgs{:});

    if ~options.AsOpenMINDS
        results = data;
    elseif isempty(data)
        results = cell(1, 0);
    else
        results = readInstances(data);
    end
end

function instances = readInstances(data)
% readInstances - Read query results in instance shape as openMINDS instances
    if ~iscell(data)
        data = num2cell(data);
    end
    nodes = reshape(omkg.internal.kg.simplifyNode(data), 1, []);

    isInstanceShaped = cellfun(@(node) isstruct(node) && isfield(node, 'at_id') ...
        && isfield(node, 'at_type'), nodes);
    if ~all(isInstanceShaped)
        error('OMKG:kgquery:NotInstanceShaped', ...
            ['Result %d of the query has no "@id" or no "@type", so it ', ...
            'cannot be read as an openMINDS instance. Add "@id" and "@type" ', ...
            'to the query, or set AsOpenMINDS to false to get the results ', ...
            'as the KG returns them.'], find(~isInstanceShaped, 1))
    end

    instances = omkg.internal.KGDeserializer().deserialize(nodes);
    instances = reshape(instances, 1, []);
    classNames = cellfun(@class, instances, 'UniformOutput', false);
    if isscalar(unique(classNames))
        instances = [instances{:}];
    end
end
