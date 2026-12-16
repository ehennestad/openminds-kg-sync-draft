function identifier = getIdentifierUUID(identifier)
    if startsWith(identifier, omkg.internal.constants.KgInstanceIRIPrefix + "/")
        identifier = extractAfter(identifier, omkg.internal.constants.KgInstanceIRIPrefix + "/");
    end
end
