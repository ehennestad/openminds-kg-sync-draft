function queryJson = buildFilterQuery(type, filter)
% buildFilterQuery - KG query for the instances of a type whose properties hold given values
%
% Syntax:
%   queryJson = omkg.internal.kg.buildFilterQuery(type, filter)
%
% Description:
%   Builds the query that kglist and kgcount run for their Filter option.
%   Each field of filter is assigned to the property of the same name of
%   a new instance of type, and the query requires every one of those
%   properties to match, with the rules of
%   omkg.internal.kg.buildExistenceQuery. The query returns the @id of
%   each matching KG instance.
%
% Input Arguments:
%   type - The openMINDS type to query (openminds.enum.Types)
%   filter - Struct with one field per property of type, holding the
%       value that property must have
%
% Output Arguments:
%   queryJson - The query as JSON text (string)
%
% Errors:
%   OMKG:Filter:InvalidFilter - A value cannot be matched in a KG query:
%       an empty value, a linked instance without a KG identifier, or an
%       embedded instance without identifying values.
%
% See also: omkg.internal.kg.buildExistenceQuery, kglist, kgcount

    arguments
        type (1,1) openminds.enum.Types
        filter (1,1) struct
    end

    template = feval(type.ClassName);
    filterNames = string(fieldnames(filter));
    for name = reshape(filterNames, 1, [])
        template.(name) = filter.(name);
    end
    queryJson = omkg.internal.kg.buildExistenceQuery(template, ...
        struct(char(string(type)), {filterNames}));

    if queryJson == ""
        error("OMKG:Filter:InvalidFilter", ...
            ['The Filter cannot be matched in a KG query. Every value must ', ...
            'be non-empty, a linked instance in it must carry a KG identifier ', ...
            '(pull or save it first) or be an openMINDS library instance, and ', ...
            'an embedded instance must hold its identifying values.'])
    end
end
