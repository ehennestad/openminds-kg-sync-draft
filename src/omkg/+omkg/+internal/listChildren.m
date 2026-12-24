function children = listChildren(instance, propertyName)
% listChildren - The instances a linked or embedded property holds, as a row cell array
%
% Syntax:
%   children = omkg.internal.listChildren(instance, propertyName)
%
% Input Arguments:
%   instance (1,1) openminds.Node
%   propertyName (1,1) string - A linked or embedded property of instance
%
% Output Arguments:
%   children - Row cell array of openminds.Node, {} when the property is empty

    arguments
        instance (1,1) openminds.Node
        propertyName (1,1) string
    end

    value = instance.(propertyName);
    if isempty(value)
        children = {};
    elseif openminds.utility.isMixedInstance(value)
        children = reshape(value.Instances, 1, []);
    else
        children = reshape(num2cell(value), 1, []);
    end
end
