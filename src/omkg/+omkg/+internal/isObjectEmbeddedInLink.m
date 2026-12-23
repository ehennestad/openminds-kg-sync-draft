function tf = isObjectEmbeddedInLink(instance)
% isObjectEmbeddedInLink - Whether an instance was read from an object embedded in a link property
%
% Syntax:
%   tf = omkg.internal.isObjectEmbeddedInLink(instance)
%
% Input Arguments:
%   instance (1,1) openminds.Node
%
% Description:
%   Some KG documents embed an object in a property that openMINDS defines
%   as a link, for example a ContentType with only a name in the format of
%   a WebResource. The object has no identifier in the KG.
%   omkg.internal.KGDeserializer gives it a blank node identifier that
%   starts with "_:embedded-", and this function recognises it. kgsave
%   writes such an object inside the instance that holds it, as it was
%   read, and never as an instance of its own.
%
%   The mark is part of the identifier, so it stays with the object when
%   the instance is saved to a MAT file or a JSON-LD file.
%
% See also: omkg.internal.KGInstanceWriter, omkg.internal.KGSerializer

    arguments
        instance (1,1) openminds.Node
    end

    tf = startsWith(string(instance.id), omkg.internal.constants.EmbeddedObjectIdPrefix);
end
