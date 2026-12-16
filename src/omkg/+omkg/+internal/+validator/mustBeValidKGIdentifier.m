function mustBeValidKGIdentifier(identifier)
% mustBeValidKGIdentifier - Validate identifier as UUID (optionally prefixed).
%
% Supports Knowledge Graph identifiers of the form:
%   <KgInstanceIRIPrefix><uuid> or just <uuid>.
%
% identifier may be a string array; each element is checked. Throws an
% error for the first one that is not valid.

    arguments
        identifier string
    end

    for i = 1:numel(identifier)
        omkg.internal.validator.mustBeValidUUID(omkg.internal.util.getIdentifierUUID(identifier(i)))
    end
end
