function mustNameProperties(filter, type)
% mustNameProperties - Validate that every field of a struct names a property of an openMINDS type
%
%   mustNameProperties(filter, type) raises
%   OMKG:validator:InvalidPropertyName, listing the property names of
%   type, when a field of filter is not one of them.

    instanceProps = string(properties(feval(type.ClassName)));
    filterNames = string(fieldnames(filter));
    isProperty = ismember(filterNames, instanceProps);
    if ~all(isProperty)
        error("OMKG:validator:InvalidPropertyName", ...
            ['Filter field "%s" is not a property of type "%s". ' ...
            'Use one of these property names:\n%s\n'], ...
            filterNames(find(~isProperty, 1)), string(type), ...
            strjoin("  - " + instanceProps, newline))
    end
end
